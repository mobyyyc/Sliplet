import XCTest
import Synchronization
@testable import Sliplet

@MainActor final class AppleReceiptReaderTests: XCTestCase {
    private func photo() throws -> ReceiptImage { try ReceiptImage.decode(SyntheticFixture.imageData()) }

    private func fixture(_ heading: String = "MAPLE GROVE MARKET") throws -> OCRResult {
        let rows: [(String, Double, Double)] = [
            (heading, 0.1, 0.92), ("2026-10-01", 0.1, 0.85), ("APPLE JUICE", 0.1, 0.72),
            ("2.50", 0.75, 0.705), ("GREEN TEA 4.00", 0.1, 0.62), ("TOTAL 6.50", 0.1, 0.50)
        ]
        return try OCRResult(lines: rows.map { text, x, y in
            ReceiptOCRLine(id: UUID(), text: text, engineConfidence: 0.9,
                           boundingBox: try ReceiptOCRBox(x: x, y: y, width: x > 0.5 ? 0.12 : 0.4, height: 0.02))
        }, revision: 3)
    }

    #if DEBUG && targetEnvironment(simulator)
    func testInvalidPairPreservesHeadingSuggestion() async throws {
        let events = Mutex<[String]>([])
        let original = try fixture(), image = try photo()
        let result = try await AppleReceiptReader.$observer.withValue({ event in
            events.withLock { $0.append(event.rawValue) }
        }) {
            try await AppleReceiptReader.read(original, photo: image) { _, _ in
                .init(merchant: 1, pairs: [999])
            }
        }
        XCTAssertNil(result.fields.merchant)
        XCTAssertEqual(result.suggestedMerchantHeading, original.lines[0])
        XCTAssertEqual(result.fields.items.count, 1)
        XCTAssertEqual(events.withLock { Array($0.suffix(3)) }, ["invalidPair", "merchantSuggested", "applied"])
        XCTAssertNil(AppleReceiptReader.observer)
    }
    #endif

    func testModelCanOnlySelectPrintedEvidenceAndKeepsReviewOpen() async throws {
        let original = try fixture()
        let extraction = try await AppleReceiptReader.read(original, photo: photo()) { _, choices in
            XCTAssertTrue(choices.prompt.contains("1. MAPLE GROVE MARKET"))
            XCTAssertTrue(choices.prompt.contains("1. APPLE JUICE | 2.50"))
            XCTAssertFalse(choices.prompt.contains("GREEN TEA"))
            return .init(merchant: 1, pairs: [1])
        }
        try extraction.validate()
        XCTAssertEqual(extraction.rawOCR, original.lines)
        let parsed = try JSONDecoder().decode(ParsedReceipt.self, from: extraction.rawParserOutput)
        XCTAssertNil(parsed.merchant)
        XCTAssertEqual(extraction.suggestedMerchantHeading, original.lines[0])
        XCTAssertEqual(parsed.lines.map(\.amount), [250, 400])
        XCTAssertEqual(parsed.lines.first?.sourceLineIDs, [original.lines[2].id, original.lines[3].id])
        XCTAssertEqual(parsed.total, 650)
        XCTAssertNil(parsed.currency)
        let draft = ReceiptReviewDraft(parsed: parsed, useDefaultCurrency: true)
        XCTAssertTrue(draft.merchant.isEmpty)
        XCTAssertFalse(draft.sourceChecked)
        let checks = ReceiptReviewGuidance.checks(draft: draft, extraction: extraction)
        XCTAssertTrue(checks.contains { $0.target == .line(parsed.lines[0].id) })
        XCTAssertTrue(checks.contains { $0.target == .receipt })
    }

    func testValidPairSurvivesInvalidHeadingAndExtraneousIndices() async throws {
        let original = try fixture()
        let result = try await AppleReceiptReader.read(original, photo: photo()) { _, choices in
            XCTAssertFalse(choices.headingOnly)
            return .init(merchant: .min, pairs: [0, 1, .max])
        }
        try result.validate()
        XCTAssertNil(result.fields.merchant)
        XCTAssertEqual(result.rawOCR, original.lines)
        XCTAssertTrue(result.issues.contains { $0.code == "merchant_missing" })
        XCTAssertNil(result.suggestedMerchantHeading)
        let parsed = try JSONDecoder().decode(ParsedReceipt.self, from: result.rawParserOutput)
        XCTAssertEqual(parsed.lines.map(\.amount), [250, 400])
        XCTAssertEqual(parsed.lines.first?.sourceLineIDs, [original.lines[2].id, original.lines[3].id])
    }

    func testHeadingOnlyOmitsPairRequest() async throws {
        let original = try fixture()
        let input = OCRResult(lines: Array(original.lines.prefix(2)) + original.lines.suffix(2), revision: 3)
        let result = try await AppleReceiptReader.read(input, photo: photo()) { _, choices in
            XCTAssertTrue(choices.headingOnly)
            XCTAssertFalse(choices.prompt.contains("Item-price pairs"))
            return .init(merchant: 1, pairs: [])
        }
        XCTAssertNil(result.fields.merchant)
        XCTAssertEqual(result.suggestedMerchantHeading, original.lines[0])
        XCTAssertEqual(result.fields.items.count, 1)
    }

    func testInvalidSelectionAndModelFailurePreserveVision() async throws {
        let original = try fixture()
        for pairs in [[0], [-1], [2], [1, 1]] {
            let extraction = try await AppleReceiptReader.read(original, photo: photo()) { _, _ in
                .init(merchant: 0, pairs: pairs)
            }
            XCTAssertNil(extraction.fields.merchant)
            XCTAssertEqual(extraction.fields.items.count, 1)
            XCTAssertEqual(extraction.recognizer, "Apple Vision accurate")
        }
        let extraction = try await AppleReceiptReader.read(original, photo: photo()) { _, _ in
            throw ReceiptModelError.malformedResponse
        }
        XCTAssertEqual(extraction.rawOCR, original.lines)
        XCTAssertNil(extraction.fields.merchant)
    }

    func testKnownMerchantSkipsModelAndCancellationStopsPublication() async throws {
        let original = try fixture("COSTCO")
        let extraction = try await AppleReceiptReader.read(original, photo: photo()) { _, _ in
            XCTFail("Known merchant with matching rows should bypass the model")
            return .init(merchant: 0, pairs: [])
        }
        XCTAssertEqual(extraction.fields.merchant, "COSTCO")
        let unknown = try fixture(), input = try photo()
        let task = Task {
            try await AppleReceiptReader.read(unknown, photo: input) { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return .init(merchant: 1, pairs: [1])
            }
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled selection published")
        } catch is CancellationError {}
    }
}
