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
            XCTAssertEqual(source.mediaType, ReceiptPDF.mediaType)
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

    func testRejectsMalformedAndMultipagePDF() throws {
        for data in [Data("%PDF-1.7 invalid data".utf8), ReceiptPDFFixture.make(scanned: false, pages: 2)] {
            XCTAssertThrowsError(try ReceiptImage.decodeOriginal(data)) { error in
                guard case ImportFailure.unsupportedPDF = error else { return XCTFail("Expected a PDF validation error") }
            }
        }
    }
}
