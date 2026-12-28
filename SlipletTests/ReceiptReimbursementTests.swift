import PDFKit
import XCTest
@testable import Sliplet

@MainActor final class ReceiptReimbursementTests: XCTestCase {
    func testPreviewDeduplicatesRecordsAndPreservesCurrenciesAndMissingTotals() throws {
        var cad = SearchFixture.record()
        cad.organization = .init(tags: ["Work"])
        var usd = SearchFixture.record()
        usd.organization = .init(tags: ["WORK"])
        var fields = usd.current.fields
        let currency = try ReceiptCurrency(code: "USD", minorUnitScale: 2)
        fields.currency = currency
        fields.total = ReceiptMoney(minorUnits: -456, currency: currency)
        replaceFields(&usd, with: fields)
        var missing = SearchFixture.record()
        missing.organization = .init(tags: ["Work"])
        var missingFields = missing.current.fields
        missingFields.total = nil
        missingFields.merchant = "=HYPERLINK(\"Fictional, text\")"
        replaceFields(&missing, with: missingFields)
        let report = ReceiptReimbursement(tag: "work", records: [cad, cad, usd, missing, SearchFixture.record()])
        XCTAssertEqual(report.rows.map(\.id), [cad.id, usd.id, missing.id])
        XCTAssertEqual(report.totals.map(\.code), ["CAD", "USD"])
        XCTAssertEqual(report.totals.map(\.amount), [3, Decimal(-456) / 100])
        XCTAssertEqual(report.missingTotal, 1)

        let csv = String(decoding: try report.csv(), as: UTF8.self)
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}Purchase date,Merchant,Currency,Total,Status,Original receipt"))
        XCTAssertTrue(csv.contains(",USD,-4.56,"))
        XCTAssertTrue(csv.contains("\"'=HYPERLINK(\"\"Fictional, text\"\")\",CAD,,"))
        XCTAssertTrue(csv.contains("Receipts/0003.png"))
        XCTAssertFalse(csv.contains("Receipts/0004.png"))
    }

    func testSelectionUsesOnlyCheckedReceiptsRegardlessOfTags() throws {
        let untagged = SearchFixture.record()
        var tagged = SearchFixture.record()
        tagged.organization = .init(archived: true, tags: ["Existing"])
        var notSelected = SearchFixture.record()
        notSelected.organization = .init(tags: ["Existing"])

        let report = ReceiptReimbursement(
            selectedIDs: [untagged.id, tagged.id],
            records: [notSelected, tagged, tagged, untagged]
        )
        XCTAssertNil(report.tag)
        XCTAssertEqual(report.rows.map(\.id), [tagged.id, untagged.id])
        XCTAssertEqual(report.totals.map(\.amount), [6])
        let csv = String(decoding: try report.csv(), as: UTF8.self)
        XCTAssertTrue(csv.contains("Receipts/0002.png"))
        XCTAssertFalse(csv.contains("Receipts/0003.png"))
        XCTAssertTrue(ReceiptReimbursement(selectedIDs: [], records: [untagged, tagged]).rows.isEmpty)
    }

    func testArchiveContainsVerifiedImageAndPDFAndRemovesTemporaryFiles() async throws {
        let folder = URL.temporaryDirectory.appendingPathComponent("Sliplet-reimbursement-test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try ReceiptStore(directory: folder, keyProvider: SearchFixture.Key())
        let imageBytes = try SyntheticFixture.imageData()
        let pdfBytes = ReceiptPDFFixture.make(scanned: false)
        let image = try await taggedReceipt(in: store, original: imageBytes, mediaType: "image/png")
        let pdf = try await taggedReceipt(in: store, original: pdfBytes, mediaType: ReceiptPDFSource.mediaType)
        let unselected = try await taggedReceipt(in: store, original: imageBytes, mediaType: "image/png")
        let report = ReceiptReimbursement(selectedIDs: [image.id, pdf.id], records: [image, unselected, pdf])
        let permit = ReceiptOperationPermit()
        let archive = try await ReceiptReimbursementArchive.prepare(report, permit: permit) { row in
            try await store.originalImage(receiptID: row.id, expectedRevision: row.revisionID)
        }
        let combined = try await ReceiptReimbursementArchive.prepare(report, permit: permit, pdf: true) { row in
            try await store.originalImage(receiptID: row.id, expectedRevision: row.revisionID)
        }
        let document = try XCTUnwrap(PDFDocument(url: combined.url))
        XCTAssertGreaterThanOrEqual(document.pageCount, 2)
        combined.discard()
        XCTAssertFalse(FileManager.default.fileExists(atPath: combined.url.path))
        let archiveBytes = try Data(contentsOf: archive.url)
        XCTAssertEqual(Array(archiveBytes.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
        XCTAssertNotNil(archiveBytes.range(of: Data("Expenses.csv".utf8)))
        XCTAssertNotNil(archiveBytes.range(of: Data("Receipts/0001.png".utf8)))
        XCTAssertNotNil(archiveBytes.range(of: Data("Receipts/0002.pdf".utf8)))
        let directory = archive.url.deletingLastPathComponent()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [archive.url.lastPathComponent])

        for (name, bytes) in [("Fictional reimbursement.zip", archiveBytes), ("Fictional original.png", imageBytes),
                              ("Fictional original.pdf", pdfBytes), ("Fictional expenses.csv", try report.csv())] {
            let attachment = XCTAttachment(data: bytes, uniformTypeIdentifier: "public.data")
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        archive.discard()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))

        do {
            _ = try await ReceiptReimbursementArchive.prepare(report, permit: permit) { _ in
                permit.revoke()
                return imageBytes
            }
            XCTFail("An interrupted export cannot be published")
        } catch { XCTAssertTrue(error is CancellationError) }
    }

    private func taggedReceipt(in store: ReceiptStore, original: Data, mediaType: String) async throws -> ReceiptRecord {
        let record = try await store.create(extraction: SearchFixture.extraction(), originalImage: original, mediaType: mediaType)
        return try await store.setTags(id: record.id, expected: [], tags: ["Work"])
    }

    private func replaceFields(_ record: inout ReceiptRecord, with fields: ReceiptFields) {
        let previous = record.current
        record = ReceiptRecord(id: record.id, createdAt: record.createdAt, updatedAt: record.updatedAt,
            original: record.original, asset: record.asset,
            revisions: Array(record.revisions.dropLast()) +
                [ReceiptRevision(id: previous.id, createdAt: previous.createdAt, fields: fields, review: .draft)],
            organization: record.organization)
    }
}
