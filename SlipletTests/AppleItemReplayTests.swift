#if DEBUG && targetEnvironment(simulator)
import XCTest
@testable import Sliplet

final class AppleItemReplayTests: XCTestCase {
    private func row(_ text: String, y: Double) throws -> ReceiptOCRLine {
        .init(id: UUID(), text: text, engineConfidence: 1,
              boundingBox: try ReceiptOCRBox(x: 0.1, y: y, width: 0.6, height: 0.03))
    }

    func testIndependentOfMerchantAndRejectsConflictingSelections() throws {
        let name = try row("GINGER TEA", y: 0.7)
        let price = try row("2.75", y: 0.65)
        let other = try row("APPLE", y: 0.60)
        var parsed = ParsedReceipt(merchant: "Example Market")
        parsed.issues = [.init(code: "unpriced_source_row", sourceLineIDs: [name.id, other.id], detail: nil),
                         .init(code: "unpaired_amount", sourceLineIDs: [price.id], detail: nil)]
        let replay = AppleItemReplay(parsed, lines: [name, price, other])
        XCTAssertEqual(replay.options.count, 2)
        for invalid in [[1, 2], [1, 1], [0, -1, Int.max], []] {
            XCTAssertTrue(replay.applying(invalid, to: parsed).lines.isEmpty)
        }
        let updated = replay.applying([1], to: parsed)
        XCTAssertEqual(updated.lines.first?.sourceLineIDs, [name.id, price.id])
        XCTAssertEqual(updated.lines.first?.amount, 275)
        XCTAssertEqual(updated.merchant, parsed.merchant)
        XCTAssertNil(updated.total)
    }

    func testContinuationRetainsPriceAndIdentity() throws {
        let first = try row("ROASTED", y: 0.7)
        let last = try row("ALMONDS 4.50", y: 0.65)
        let item = ParsedReceipt.Line(kind: "purchase", description: "ALMONDS", amount: 450,
                                      quantity: nil, sourceLineIDs: [last.id])
        let parsed = ParsedReceipt(lines: [item], issues: [
            .init(code: "unpriced_source_row", sourceLineIDs: [first.id], detail: nil)
        ])
        let replay = AppleItemReplay(parsed, lines: [first, last])
        let updated = replay.applying([1], to: parsed)
        XCTAssertEqual(updated.lines.map(\.id), [item.id])
        XCTAssertEqual(updated.lines.first?.description, "ROASTED ALMONDS")
        XCTAssertEqual(updated.lines.first?.sourceLineIDs, [first.id, last.id])
        XCTAssertEqual(updated.lines.first?.amount, item.amount)
    }
}
#endif
