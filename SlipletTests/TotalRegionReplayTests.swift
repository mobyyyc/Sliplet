#if DEBUG && targetEnvironment(simulator)
import XCTest
@testable import Sliplet

final class TotalRegionReplayTests: XCTestCase {
    private func line(_ text: String, _ y: Double = 0.32) throws -> ReceiptOCRLine {
        .init(id: UUID(), text: text, engineConfidence: 0.9,
              boundingBox: try ReceiptOCRBox(x: 0.1, y: y, width: 0.8, height: 0.03))
    }

    private func band(_ lines: [ReceiptOCRLine]) -> TotalRegionReplay.Band? {
        TotalRegionReplay.band(lines, parsed: ReceiptParser.parse(lines))
    }

    func testRoutingSkipsClearTotalsAndCompetingLabels() throws {
        let total = try line("TOTAL 5.00")
        XCTAssertNil(band([total]))
        XCTAssertNil(band([total, try line("VISA 5.00", 0.2)]))
        XCTAssertNil(band([total, try line("CASH 10.00", 0.2)]))
        XCTAssertNotNil(band([total, try line("DEBIT 4.00", 0.2)]))
        XCTAssertNil(band([total, try line("TOTAL 6.00", 0.2)]))
        XCTAssertNil(band([try line("SOAP 5.00")]))
    }

    func testRequiresUniqueAlignedPrintedTotal() throws {
        let target = try XCTUnwrap(band([try line("TOTAL")]))
        let good = try line("TOTAL CAD 5.00")
        let result = try TotalRegionReplay.candidate([good], band: target, currency: .cad)
        XCTAssertEqual(result?.amount.minorUnits, 500)
        XCTAssertEqual(result?.evidence, [good])
        for invalid in ["CASH 5.00", "DEBIT 5.00", "TOTAL 5.00 4.00", "TOTAL USD 5.00", "SUBTOTAL 5.00", "TOTAL - 5.00"] {
            XCTAssertNil(try TotalRegionReplay.candidate([line(invalid)], band: target, currency: .cad))
        }
        XCTAssertNil(try TotalRegionReplay.candidate([line("TOTAL 5.00", 0.42)], band: target, currency: .cad))
        XCTAssertNil(try TotalRegionReplay.candidate([good, line("TOTAL 5.00", 0.25)], band: target, currency: .cad))
    }

    func testWideBandCoversMissingHeadingWithoutBorrowingTender() throws {
        let lines = [try line("SOAP 4.00")]
        let wide = try XCTUnwrap(TotalRegionReplay.footer(lines, parsed: ReceiptParser.parse(lines)))
        XCTAssertEqual(wide.lower, 0)
        XCTAssertEqual(wide.upper, 0.55)
        XCTAssertNil(try TotalRegionReplay.candidate([line("CASH 5.00")], band: wide, currency: .cad))
        let competing = try [line("TOTAL", 0.2), line("TOTAL", 0.4)]
        XCTAssertNil(TotalRegionReplay.footer(competing, parsed: ReceiptParser.parse(competing)))
        let resolved = [try line("TOTAL 5.00")]
        XCTAssertNil(TotalRegionReplay.footer(resolved, parsed: ReceiptParser.parse(resolved)))
    }

    func testAuditSeparatesPaymentFromSaleAndIgnoresRates() throws {
        let expected = ReceiptMoney(minorUnits: 500, currency: .cad)
        let input = try [line("TOTAL", 0.5), line("VISA 5.00", 0.4)]
        XCTAssertEqual(TotalFailureAudit.trace(input, expected: expected), "adjacent+label+payment")
        XCTAssertEqual(TotalFailureAudit.trace([try line("AMOUNT 5.00")], expected: expected), "amount+noLabel")
        XCTAssertEqual(TotalFailureAudit.trace([try line("SUBTOTAL 5.00")], expected: expected), "noLabel+subtotal")
        XCTAssertFalse(TotalFailureAudit.contains("TAX 5.00%", expected))
        XCTAssertFalse(TotalFailureAudit.contains("BOX 15.00", expected))
    }

    func testAuditRecordsFirstRejection() throws {
        let target = try XCTUnwrap(band([try line("TOTAL")]))
        let cases: [([ReceiptOCRLine], TotalRegionReplay.Rejection)] = try [
            ([line("VISA 5.00")], .noLabel),
            ([line("TOTAL")], .noPrice),
            ([line("TOTAL 4.00 5.00")], .ambiguousSyntax),
            ([line("TOTAL USD 5.00")], .currency),
            ([line("TOTAL 5.00", 0.42)], .displaced),
            ([line("TOTAL 5.00"), line("TOTAL 4.00", 0.5)], .competingLabels)
        ]
        for (input, reason) in cases {
            var rejections = [TotalRegionReplay.Rejection]()
            let result = try TotalRegionReplay.candidate(input, band: target, currency: .cad) { rejections.append($0) }
            XCTAssertNil(result)
            XCTAssertEqual(rejections, [reason])
        }
    }

    func testFooterAnchorIsOnlyACropHint() throws {
        let payment = try line("DEBIT 4.00", 0.01)
        let target = try XCTUnwrap(band([payment]))
        XCTAssertNil(target.anchor)
        XCTAssertEqual(target.lower, 0)
        XCTAssertNil(try TotalRegionReplay.candidate([payment], band: target, currency: .cad))
    }
}
#endif
