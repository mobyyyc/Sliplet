import XCTest
@testable import Sliplet

@MainActor final class ReceiptPDFTests: XCTestCase {
    private struct FixtureKey: ReceiptStoreKeyProvider {
        func loadKey() throws -> Data? { Data(repeating: 0x9D, count: 32) }
        func createKey() throws -> Data { Data(repeating: 0x9D, count: 32) }
    }

    func testTextLayerAndScanReadDistinctlyAndKeepExactPDFOriginals() async throws {
        let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: FixtureKey())
        for scanned in [false, true] {
            let pdf = ReceiptPDFFixture.make(scanned: scanned)
            let source = try ReceiptImage.decodeOriginal(pdf)
            XCTAssertEqual(source.originalBytes, pdf)
            XCTAssertEqual(source.mediaType, ReceiptPDFSource.mediaType)
            let extraction: ReceiptExtraction
            if scanned {
                XCTAssertNil(try ReceiptPDF.text(in: source))
                extraction = try ReceiptParser.extraction(ReceiptRecognitionJob().run(source))
                XCTAssertEqual(extraction.recognizer, "Apple Vision accurate")
            } else {
                let text = try XCTUnwrap(ReceiptPDF.text(in: source))
                XCTAssertTrue(text.lines.allSatisfy { $0.boundingBox != nil && $0.engineConfidence == nil })
                extraction = try ReceiptParser.extraction(text, recognizer: "PDFKit embedded text")
                XCTAssertEqual(extraction.recognizer, "PDFKit embedded text")
            }

            let expected = scanned ? "NOFRILLS" : ReceiptPDFFixture.textMerchant
            XCTAssertEqual(extraction.fields.merchant, expected)
            XCTAssertEqual(extraction.fields.items.map(\.description), ["APPLES", "BREAD"])
            XCTAssertEqual(extraction.fields.items.compactMap { $0.amount?.minorUnits }, [425, 350])
            XCTAssertEqual(extraction.fields.subtotal?.minorUnits, 775)
            XCTAssertEqual(extraction.fields.total?.minorUnits, 775, extraction.rawOCR.map(\.text).joined(separator: " | "))

            let record = try await store.create(extraction: extraction, originalImage: source.originalBytes, mediaType: source.mediaType)
            let restored = try await store.originalImage(receiptID: record.id)
            XCTAssertEqual(restored, pdf)
            XCTAssertEqual(try ReceiptImage.decodeOriginal(restored).pdfBytes, pdf)
        }
    }

    func testPartialTextFallsBackToVisionAndCompleteTextSkipsOCR() throws {
        let complete = try ReceiptImage.decodeOriginal(ReceiptPDFFixture.make(scanned: false))
        let text = try ReceiptPDF.read(complete) {
            XCTFail("Complete embedded text should not require OCR")
            throw ImportFailure.recognitionFailed
        }
        XCTAssertEqual(text.recognizer, "PDFKit embedded text")

        let hybrid = try ReceiptImage.decodeOriginal(ReceiptPDFFixture.make(scanned: true, partialTextLayer: true))
        XCTAssertEqual(try ReceiptPDF.text(in: hybrid)?.lines.map(\.text), ["NO FRILLS"])
        let read = try ReceiptPDF.read(hybrid) { try ReceiptRecognitionJob().run(hybrid) }
        XCTAssertEqual(read.recognizer, "Apple Vision accurate")
        XCTAssertEqual(read.fields.items.compactMap { $0.amount?.minorUnits }, [425, 350])
        XCTAssertEqual(read.fields.total?.minorUnits, 775)

        let retryFailed = try ReceiptPDF.read(hybrid) { throw ImportFailure.recognitionFailed }
        XCTAssertEqual(retryFailed.rawOCR.map(\.text), ["NO FRILLS"])
        XCTAssertThrowsError(try ReceiptPDF.read(hybrid) { throw CancellationError() }) { error in
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testMixedHandoffRetainsPDFBytesAndRejectsUnsupportedPDFAsABatch() throws {
        let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let inbox = SharedReceiptInbox(directory: directory.appendingPathComponent("inbox"))
        let url = directory.appendingPathComponent("text.pdf")
        let pdf = ReceiptPDFFixture.make(scanned: false)
        try pdf.write(to: url)
        let image = directory.appendingPathComponent("photo.png")
        try SyntheticFixture.imageData().write(to: image)
        let invalid = directory.appendingPathComponent("multipage.pdf")
        try ReceiptPDFFixture.make(scanned: false, pages: 2).write(to: invalid)
        XCTAssertThrowsError(try inbox.addBatch(from: [url, invalid]))
        XCTAssertTrue(try inbox.pendingIDs().isEmpty)
        let added = try inbox.addBatch(from: [image, url])
        XCTAssertEqual(try inbox.pendingIDs(), added.ids)
        XCTAssertEqual(try inbox.read(added.ids[1]), pdf)
        XCTAssertNotNil(try inbox.thumbnail(added.ids[1]))
        XCTAssertEqual(try inbox.add(pdf).duplicatesSkipped, 1)
        try inbox.remove(added.ids[1])
        XCTAssertEqual(try inbox.pendingIDs(), [added.ids[0]])
    }

    func testCheckpointAndEncryptedBackupPreservePDFOriginal() async throws {
        let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try ReceiptStore(directory: directory.appendingPathComponent("source"), keyProvider: FixtureKey())
        let pdf = ReceiptPDFFixture.make(scanned: false)
        let id = UUID()
        let checkpoint = ReceiptImportCheckpoint(id: id, fromCamera: false, adjustment: .init(),
                                                 step: 0, useAI: false, covers: [], review: nil)
        try await source.writePendingImport(checkpoint, original: pdf, sharedHandoff: true)
        let (resumed, image) = try await source.readPendingImport()
        XCTAssertEqual(resumed.id, id)
        XCTAssertEqual(image.originalBytes, pdf)
        let extraction = try ReceiptPDF.read(image) { throw ImportFailure.recognitionFailed }
        let record = try await source.create(extraction: extraction, originalImage: image.originalBytes,
                                             mediaType: image.mediaType, pendingImportID: id)

        let export = directory.appendingPathComponent("wallet.slipletbackup")
        let password = "fictional-pdf-backup-test"
        let permit = ReceiptOperationPermit()
        try await source.exportBackup(to: export, password: password, permit: permit)
        let prepared = try await ReceiptBackupPreparation.prepare(url: export, password: password, permit: permit)
        let target = try ReceiptStore(directory: directory.appendingPathComponent("target"), keyProvider: FixtureKey())
        let preview = try await target.previewBackup(prepared, permit: permit)
        _ = try await target.mergeBackup(prepared, expected: preview, permit: permit)
        let restored = try await target.originalImage(receiptID: record.id)
        XCTAssertEqual(restored, pdf)
    }

    func testRejectsMalformedAndMultipagePDF() throws {
        for data in [Data("%PDF-1.7 invalid data".utf8), ReceiptPDFFixture.make(scanned: false, pages: 2)] {
            XCTAssertThrowsError(try ReceiptImage.decodeOriginal(data)) { error in
                guard case ImportFailure.unsupportedPDF = error else { return XCTFail("Expected a PDF validation error") }
            }
        }
    }
}
