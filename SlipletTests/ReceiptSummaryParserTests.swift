import XCTest
@testable import Sliplet

final class ReceiptSummaryParserTests: XCTestCase {
    private func source(_ text: String) -> [ReceiptOCRLine] {
        text.split(separator: "\n").map { .init(id: UUID(), text: String($0), engineConfidence: nil) }
    }
    private func box(_ text: String, x: Double, y: Double, width: Double = 0.25) throws -> ReceiptOCRLine {
        .init(id: UUID(), text: text, engineConfidence: nil,
              boundingBox: try ReceiptOCRBox(x: x, y: y, width: width, height: 0.02))
    }
    func testTotalNamedProductsDoNotStopPurchases() {
        let p = ReceiptParser.parse(source("FICTIONAL SHOP CAD\nTOTAL CEREAL 3.00\nTOTAL PROTEIN BAR 2.00\nBREAD 1.00\nTOTAL 6.00"))
        XCTAssertEqual(p.lines.map(\.description), ["TOTAL CEREAL", "TOTAL PROTEIN BAR", "BREAD"])
        XCTAssertEqual(p.total, 600)
    }
    func testSubtotalDoesNotDiscardLaterDepartmentPurchases() {
        let p = ReceiptParser.parse(source("FICTIONAL SHOP CAD\nSOAP 2.00\nSUBTOTAL 2.00\nBREAD 1.00\nHST 0.26\nTOTAL 3.26\nADVERTISEMENT 9.00"))
        XCTAssertEqual(p.lines.map(\.description), ["SOAP", "BREAD", "HST"])
        XCTAssertEqual(p.subtotal, 200); XCTAssertEqual(p.total, 326)
    }
    func testSummaryAliasesAndDecorations() {
        for label in ["GRAND TOTAL", "TOTAL DUE", "AMOUNT DUE", "TOTAL À PAYER", "TOTAL A PAYER", "TOTAL TTC", "# TOTAL", "• TOTAL"] {
            let p = ReceiptParser.parse(source("FICTIONAL SHOP CAD\nSOAP 3.00\n\(label): CAD 3.00"))
            XCTAssertEqual(p.total, 300, label); XCTAssertEqual(p.lines.count, 1, label)
        }
        for label in ["SUBTOTAL", "SUB TOTAL", "SOUS-TOTAL", "SOUS TOTAL"] {
            XCTAssertEqual(ReceiptParser.parse(source("\(label): 3,00")).subtotal, 300)
        }
    }
    func testPrintedSaleTotalsWithSeparateCurrencyAndTender() {
        for label in ["SALE TOTAL", "TRANSACTION TOTAL", "TOTAL AMOUNT", "TOTAL AMOUNT DUE", "AMOUNT PAYABLE"] {
            let parsed = ReceiptParser.parse(source("\(label) CA$ 3.25\nCASH 5.00\nCHANGE 1.75"))
            XCTAssertEqual(parsed.total, 325, label)
            XCTAssertEqual(parsed.currency, ExactInput.currency("CAD"))
        }
        XCTAssertEqual(ReceiptParser.parse(source("TOTAL US$3.25")).total, 325)
        XCTAssertEqual(ReceiptParser.parse(source("TOTAL $ 3.25-")).total, -325)
        for printed in ["TOTAL. $3.25", "TOTAL . 3.25", "T O T A L 3.25", "T0TAL 3.25"] {
            XCTAssertEqual(ReceiptParser.parse(source(printed)).total, 325)
        }
        for invalid in ["TOTAL .3.25", "TOTAL 1 . 3.25", "TOTAL 1$ 3.25", "TOTAL - $ 3.25", "TOTAL $ 3.25 H", "TOTAL AMOUNT SAVED 3.25",
                        "TOTAL $ 3.25\nSALE TOTAL 4.00", "TOTAL $ 3.25 4.00", "TOTAL TAX 3.25"] {
            XCTAssertNil(ReceiptParser.parse(source(invalid)).total, invalid)
        }
    }
    func testStandaloneSaleAmountNeedsReviewAndCannotOverrideTotal() {
        let input = source("PURCHASE\nAMOUNT $3.25")
        let parsed = ReceiptParser.parse(input)
        XCTAssertNil(parsed.total); XCTAssertTrue(parsed.lines.isEmpty)
        XCTAssertEqual(parsed.issues.first { $0.code == "sale_amount_review" }?.sourceLineIDs, [input[1].id])
        for invalid in ["AMOUNT $3.25", "SALE\nAMOUNT -3.25", "SALE\nAMOUNT 3.25\nTIP 1.00",
                        "SALE\nAMOUNT 3.25\nAMOUNT 2.00", "SALE\nAMOUNT 3.25\nCHANGE 1.00",
                        "PURCHASE\nAMOUNT 3.25\nPARTIAL APPROVAL", "SALE\nAMOUNT 3.25\nTOTAL",
                        "SALE\nBREAD 2.00\nAMOUNT 3.25", "REFUND\nAMOUNT 3.25"] {
            XCTAssertNil(ReceiptParser.parse(source(invalid)).total, invalid)
        }
        XCTAssertEqual(ReceiptParser.parse(source("SALE\nTOTAL 5.00\nAMOUNT 3.25")).total, 500)
    }
    func testCountsSavingsAndTenderAreNotTotalsOrPurchases() {
        let p = ReceiptParser.parse(source("SOAP 3.00\nTOTAL ITEMS 1.00\nTOTAL NUMBER OF ITEMS 1.00\nTOTAL SAVINGS 2.00\nTOTAL DISCOUNT 2.00\nDEBIT 3.00\nADVERTISEMENT 7.00"))
        XCTAssertNil(p.total); XCTAssertEqual(p.lines.map(\.description), ["SOAP"])
    }
    func testUnknownMerchantDetachedSummaryWithCurrencyUsesOnlyLocalGeometry() throws {
        let s = try [box("FICTIONAL MARKET", x: 0.1, y: 0.9), box("SOAP 3.00", x: 0.1, y: 0.7),
                     box("TOTAL DUE", x: 0.1, y: 0.5), box("CAD 3.00", x: 0.7, y: 0.47, width: 0.15)]
        let p = ReceiptParser.parse(s)
        XCTAssertEqual(p.total, 300); XCTAssertEqual(p.currency, .cad)
        XCTAssertEqual(p.lines.map(\.description), ["SOAP"])
        XCTAssertEqual(ReceiptParser.interpretationRows(ReceiptParser.rows(s), knownRetailer: false).flatMap(\.ids).count, s.count)
        XCTAssertEqual(Set(ReceiptParser.interpretationRows(ReceiptParser.rows(s), knownRetailer: false).flatMap(\.ids)), Set(s.map(\.id)))
    }
    func testDetachedTotalCannotBorrowAcrossPaymentOrWithoutGeometry() throws {
        XCTAssertNil(ReceiptParser.parse(source("TOTAL\n3.00\nDEBIT 3.00")).total)
        let s = try [box("TOTAL", x: 0.1, y: 0.5), box("DEBIT", x: 0.1, y: 0.48), box("3.00", x: 0.7, y: 0.46, width: 0.1)]
        XCTAssertNil(ReceiptParser.parse(s).total)
    }
    func testCompetingDetachedAmountsStayUnknown() throws {
        let s = try [box("TOTAL", x: 0.1, y: 0.5), box("3.00", x: 0.7, y: 0.47, width: 0.1), box("4.00", x: 0.7, y: 0.53, width: 0.1)]
        XCTAssertNil(ReceiptParser.parse(s).total)
    }
    func testMalformedAndCompetingSummariesNeverInventMoney() {
        for value in ["300", "3 00", "|3.00", "(3.00)", "- 3.00", "3.00 +", "3.00 H", "3.00 4.00"] {
            let p = ReceiptParser.parse(source("SOAP 3.00\nTOTAL \(value)"))
            XCTAssertNil(p.total, value)
            XCTAssertEqual(p.lines.count, 1, value)
        }
        let p = ReceiptParser.parse(source("TOTAL 3.00\nTOTAL DUE 4.00"))
        XCTAssertNil(p.total)
        XCTAssertTrue(p.issues.contains { $0.code == "total_conflicting" })
    }
    func testMalformedSubtotalDoesNotSuppressFollowingPurchase() {
        let p = ReceiptParser.parse(source("SUBTOTAL 3.00 4.00\nSOAP 2.00\nDEBIT 2.00"))
        XCTAssertNil(p.total); XCTAssertEqual(p.lines.map(\.description), ["SOAP"])
    }
    func testUnresolvedFinalTotalStillProtectsTheFooter() {
        let p = ReceiptParser.parse(source("SOAP 2.00\nSUBTOTAL 2.00\nTOTAL 2,00-\nFOOTER OFFER 5.00"))
        XCTAssertNil(p.total); XCTAssertEqual(p.lines.map(\.description), ["SOAP"])
    }
    func testSignsArePreservedAndRefundContextIsNotInvented() {
        XCTAssertEqual(ReceiptParser.parse(source("TOTAL -3.00")).total, -300)
        let p = ReceiptParser.parse(source("TOTAL 3,00-"))
        XCTAssertNil(p.total)
        XCTAssertTrue(p.issues.contains { $0.code == "negative_summary_check_source" })
    }
    func testUnpricedLabelCannotStealProductOrTaxAmount() throws {
        for neighbor in ["BREAD 3.00", "HST 3.00", "DEBIT 3.00"] {
            let s = try [box("TOTAL", x: 0.1, y: 0.5), box(neighbor, x: 0.5, y: 0.47)]
            XCTAssertNil(ReceiptParser.parse(s).total)
        }
    }
    func testUnknownStoreProductStillCompetesForDetachedPrice() throws {
        let s = try [box("FICTIONAL MARKET", x: 0.1, y: 0.9),
                     box("TOTAL", x: 0.1, y: 0.5),
                     box("3.00", x: 0.7, y: 0.47, width: 0.1),
                     box("BREAD", x: 0.1, y: 0.455)]
        let p = ReceiptParser.parse(s)
        XCTAssertNil(p.total)
        XCTAssertTrue(p.lines.isEmpty)
        XCTAssertEqual(ReceiptParser.interpretationRows(ReceiptParser.rows(s), knownRetailer: false).count, s.count)
    }


    func testTiltedTotalRequiresRepeatedColumnEvidence() throws {
        let input = try [box("2.00", x: 0.7, y: 0.61), box("SOAP", x: 0.1, y: 0.60),
                         box("1.00", x: 0.7, y: 0.57), box("BREAD", x: 0.1, y: 0.56),
                         box("0.40", x: 0.7, y: 0.53), box("TAX", x: 0.1, y: 0.52),
                         box("3.40", x: 0.7, y: 0.51), box("TOTAL", x: 0.1, y: 0.50)]
        let rows = ReceiptParser.rows(input)
        XCTAssertNil(ReceiptParser.parseRows(input, grouped: rows, recoverTiltedTotal: false).total)
        XCTAssertEqual(ReceiptParser.parse(input).total, 340)
        let output = ReceiptParser.interpretationRows(rows, knownRetailer: false)
        XCTAssertEqual(output.last?.ids, [input[7].id, input[6].id])
        XCTAssertEqual(output.flatMap(\.ids).count, input.count)
        XCTAssertEqual(Set(output.flatMap(\.ids)), Set(input.map(\.id)))
        XCTAssertNil(ReceiptParser.parse(Array(input.dropFirst(2))).total)
        XCTAssertNil(ReceiptParser.parse(input + [try box("9.00", x: 0.7, y: 0.47)]).total)
        var tipped = input
        tipped[5] = try box("TIP", x: 0.1, y: 0.52)
        XCTAssertNil(ReceiptParser.parse(tipped).total)
        tipped[3] = try box("GST", x: 0.1, y: 0.56)
        XCTAssertEqual(ReceiptParser.parse(tipped).total, 340)
        tipped[6] = try box("CARD 3.40", x: 0.7, y: 0.51)
        XCTAssertNil(ReceiptParser.parse(tipped).total)
        for replacement in try [box("DEBIT", x: 0.1, y: 0.52), box("PAYMENT", x: 0.1, y: 0.52),
                                box("TAX", x: 0.2, y: 0.52)] {
            var competing = input
            competing[5] = replacement
            let result = ReceiptParser.interpretationRows(ReceiptParser.rows(competing), knownRetailer: false,
                                                          recoverTiltedTotal: false)
            XCTAssertEqual(ReceiptParser.interpretationRows(ReceiptParser.rows(competing), knownRetailer: false).map(\.ids),
                           result.map(\.ids))
        }
    }

    func testExplicitFinalLabelsKeepThePrintedAmount() {
        for label in ["GRANDTOTAL", "T0TA1", "TOTAI", "TOTAL TO PAY", "MONTANT TOTAL", "合计：", "總計"] {
            XCTAssertEqual(ReceiptParser.parseWithTotalLocator(source("\(label) $3.20")).total, 320, label)
        }
        for invalid in ["TOTAL TAX 1.23", "T0TA1 CEREAL 3.00", "TOTAL TO PAY 1.2O",
                        "合计： 1.00 2.00", "PURCHASE TOTAL SAVINGS 3.20", "ORDER TOTAL - 1.00", "DEBIT 3.20\nORDER TOTAL 3.20"] {
            XCTAssertNil(ReceiptParser.parseWithTotalLocator(source(invalid)).total, invalid)
        }
        XCTAssertNil(ReceiptParser.parseWithTotalLocator(source("TOTAL 4.00\nGRANDTOTAL 3.00")).total)
    }

    func testCenteredTotalRequiresIsolatedPrintedAmount() throws {
        let label = try box("TOTAL", x: 0.4, y: 0.6, width: 0.2)
        let price = try box("$3.20", x: 0.43, y: 0.57, width: 0.14)
        let input = [label, price]
        XCTAssertNil(ReceiptParser.parse(input).total)
        XCTAssertEqual(ReceiptParser.parseWithTotalLocator(input).total, 320)
        let rows = ReceiptParser.locateTotals(ReceiptParser.rows(input))
        XCTAssertEqual(rows.flatMap(\.parts), input)
        XCTAssertEqual(rows.flatMap(\.ids), input.map(\.id))
        for competing in ["4.00", "DEBIT", "CASH", "TAX", "BREAD"] {
            let neighbor = try box(competing, x: 0.4, y: 0.54, width: 0.2)
            XCTAssertNil(ReceiptParser.parseWithTotalLocator(input + [neighbor]).total)
        }
        XCTAssertNil(ReceiptParser.parseWithTotalLocator(source("TOTAL\n$3.20")).total)
    }

    func testPaymentIsOnlyReviewEvidence() {
        let lines = source("TOTAL 3.50\nDEBIT 4.00")
        let result = ReceiptParser.parseWithTotalLocator(lines)
        XCTAssertEqual(result.total, 350)
        XCTAssertEqual(result.issues.first { $0.code == "card_total_review" }?.sourceLineIDs, lines.map(\.id))
        for payment in ["DEBIT 3.50", "VISA 1.00\nDEBIT 2.50", "CASH 5.00", "DEBIT 1.00 2.50"] {
            let matched = ReceiptParser.parseWithTotalLocator(source("TOTAL 3.50\n" + payment))
            XCTAssertFalse(matched.issues.contains { $0.code == "card_total_review" })
        }
        XCTAssertNil(ReceiptParser.parseWithTotalLocator(source("CARD 3.50")).total)
    }

    func testDetachedCurrencyHasToBeNearAndUncontested() throws {
        let label = try box("TOTAL", x: 0.1, y: 0.6)
        let amount = try box("$ 3.50", x: 0.71, y: 0.615, width: 0.12)
        let input = [label, amount]
        XCTAssertEqual(ReceiptParser.parseWithTotalLocator(input).total, 350)
        let competing = try box("VISA", x: 0.1, y: 0.63)
        XCTAssertNil(ReceiptParser.parseWithTotalLocator(input + [competing]).total)
        let other = try box("$ 5.00", x: 0.71, y: 0.585, width: 0.12)
        XCTAssertNil(ReceiptParser.parseWithTotalLocator(input + [other]).total)
    }
}
