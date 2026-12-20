import XCTest
@testable import Sliplet

final class ReceiptRetailerParserTests: XCTestCase {
    private func source(_ text: String) -> [ReceiptOCRLine] {
        text.split(separator: "\n").map { .init(id: UUID(), text: String($0), engineConfidence: nil) }
    }
    private func box(_ text: String, x: Double, y: Double, width: Double = 0.3) throws -> ReceiptOCRLine {
        .init(id: UUID(), text: text, engineConfidence: nil,
              boundingBox: try ReceiptOCRBox(x: x, y: y, width: width, height: 0.02))
    }
    func testCanonicalHeadersAndFictionalIdentities() {
        for (header, expected) in [("FICTIONAL OWNER'S NOFRILLS", "FICTIONAL OWNER'S NOFRILLS"),
                                   ("OWNER'S NOFRILLS", "NOFRILLS"), ("COSTCO WHOLESALE", "COSTCO"),
                                   ("T & T SUPERMARKET", "T&T SUPERMARKET"), ("DEMO 12 · NO FRILLS", "DEMO 12 · NO FRILLS")] {
            XCTAssertEqual(ReceiptParser.parse(source(header + "\nBREAD 4.00")).merchant, expected)
        }
    }
    func testRetailerProductNamesArePurchasesAndNotHeaders() {
        let p = ReceiptParser.parse(source("COSTCO\nCOSTCO BAG 1.00\nTOTAL 1.00"))
        XCTAssertEqual(p.lines.map(\.description), ["COSTCO BAG"])
        XCTAssertNil(ReceiptParser.parse(source("MART\nCOSTCO BAG 1.00\nTOTAL 1.00")).merchant)
    }
    func testNoFrillsPrintedTransactionTimestampAndMonthFirstFallback() {
        let p = ReceiptParser.parse(source("NOFRILLS\n26/09/19 14:25:00\nBREAD 4.00"))
        XCTAssertEqual(p.date, try? ReceiptDate(year: 2026, month: 9, day: 19))
        XCTAssertTrue(p.issues.contains { $0.code == "date_order_check" })
        XCTAssertEqual(ReceiptParser.parse(source("NOFRILLS\n12/31/26")).date, try? ReceiptDate(year: 2026, month: 12, day: 31))
    }
    func testBareShortNoFrillsDatesStayAmbiguous() {
        let s = source("NOFRILLS\n03/04/26")
        let p = ReceiptParser.parse(s)
        XCTAssertNil(p.date)
        XCTAssertTrue(p.issues.contains { $0.code == "date_conflicting" && $0.sourceLineIDs.contains(s[1].id) })
    }
    func testDateShapesAndConflictingOrders() throws {
        let expected = try ReceiptDate(year: 2026, month: 9, day: 20)
        for token in ["20/09/2026", "09/20/2026", "2026.9.20", "2026/9/20", "20-SEP-2026", "Sep 20, 2026"] {
            XCTAssertEqual(ReceiptParser.parse(source(token)).date, expected, token)
        }
        for token in ["2026/09-20", "2026-02-29", "31-APR-2026", "RETURN BY 2026-09-20"] {
            XCTAssertNil(ReceiptParser.parse(source(token)).date, token)
        }
        let lines = source("03-04-2026")
        let result = ReceiptParser.parse(lines)
        XCTAssertNil(result.date)
        XCTAssertTrue(result.issues.contains { $0.code == "date_conflicting" && $0.sourceLineIDs == [lines[0].id] })
        XCTAssertEqual(ReceiptParser.parse(source("DATE 2026-09-20\nEXPIRES 2027-01-01")).date, expected)
    }
    func testConflictingAndInvalidDatesStayUnknown() {
        for text in ["COSTCO\n2026-03-01\n2026-03-02", "COSTCO\n2026-02-30"] {
            XCTAssertNil(ReceiptParser.parse(source(text)).date)
        }
    }
    func testConservativeUnknownRetailerKeepsPricesAndCurrencyUnknown() {
        let p = ReceiptParser.parse(source("UNKNOWN MART\nSTORE CA\n1045 TEA 1.50\nCOUPON 0.25-\nTOTAL 1.25"))
        XCTAssertNil(p.currency)
        XCTAssertEqual(p.lines.map(\.description), ["1045 TEA", "COUPON"])
        XCTAssertEqual(p.lines.map(\.amount), [150, -25])
        XCTAssertEqual(p.total, 125)
    }
    func testSKUsAndUnitWordPrefixesDoNotBecomeQuantities() {
        let p = ReceiptParser.parse(source("COSTCO\n1234 XTRA CEREAL 4.00\n2 XMAS BREAD 4.00\n8877 KGREEN TEA 2.00\nTOTAL 10.00"))
        XCTAssertEqual(p.lines.map(\.description), ["1234 XTRA CEREAL", "2 XMAS BREAD", "8877 KGREEN TEA"])
        XCTAssertTrue(p.lines.allSatisfy { $0.quantity == nil })
    }
    func testCostcoSignedCouponLinksByPrintedReferenceAndKeepsItsAmount() {
        let rows = source("""
        COSTCO
        CAD
        81234 SOAP 4.00
        81235 TEA 3.00
        910001 / 81234 1.00-
        910002 / 88888 0.50-
        910003 / 81235 2.00
        TOTAL 6.00
        """)
        let parsed = ReceiptParser.parse(rows)
        let discounts = parsed.lines.filter { $0.kind == "discount" }
        XCTAssertEqual(discounts.map(\.amount), [-100])
        XCTAssertEqual(discounts.map(\.discountScope), [.item(parsed.lines[0].id)])
        XCTAssertTrue(parsed.issues.contains { $0.code == "unpaired_amount" && $0.sourceLineIDs.contains(rows[5].id) })
        XCTAssertEqual(discounts.first?.sourceLineIDs, [rows[4].id])
        XCTAssertEqual(ReceiptReviewDraft(parsed: parsed).fields.adjustments.map(\.discountScope),
                       [.item(parsed.lines[0].id)])
    }

    func testInlineRateAndPrintedExtensionMustAgree() {
        let p = ReceiptParser.parse(source("COSTCO\nSOAP 2 X 3.50 7.00\nTOTAL 7.00"))
        XCTAssertEqual(p.lines.first?.amount, 700)
        XCTAssertEqual(p.lines.first?.quantity, ExactInput.decimal("2"))
        for text in ["SOAP 2 X 3.50", "SOAP 2 X 3.50 4.00", "SOAP 4.00 2 X 3.50", "SOAP 3.50 7.00"] {
            let p = ReceiptParser.parse(source("COSTCO\n" + text))
            XCTAssertTrue(p.lines.isEmpty)
            XCTAssertTrue(p.issues.contains { ["extension_missing", "item_amount_ambiguous"].contains($0.code) })
        }
    }
    func testWeightedExtensionExactIntegerCheck() {
        let p = ReceiptParser.parse(source("NOFRILLS\nPEARS 0.375 KG @ 8.00 3.00\nTOTAL 3.00"))
        XCTAssertEqual(p.lines.first?.amount, 300)
        XCTAssertEqual(p.lines.first?.quantity, ExactInput.decimal("0.375"))
        XCTAssertEqual(ReceiptParser.parse(source("COSTCO\nPEARS 0.333 KG @ 1.00 0.33")).lines.first?.amount, 33)
        XCTAssertTrue(ReceiptParser.parse(source("COSTCO\nPEARS 0.333 KG @ 1.00 0.35")).lines.isEmpty)
    }
    func testUnrelatedOrGeometrylessRateNeverAttaches() throws {
        let p = ReceiptParser.parse(source("COSTCO\n2 X 3.50\nBREAD 4.00"))
        XCTAssertNil(p.lines.first?.quantity)
        let s = try [box("COSTCO", x: 0.1, y: 0.9), box("2 X 3.50", x: 0.1, y: 0.7), box("BREAD 4.00", x: 0.1, y: 0.67)]
        let q = ReceiptParser.parse(s)
        XCTAssertNil(q.lines.first?.quantity)
        XCTAssertEqual(q.lines.first?.sourceLineIDs, [s[2].id])
        XCTAssertTrue(q.issues.contains { $0.code == "quantity_association_uncertain" })
    }
    func testRateBoundaryClearsPendingAndTaxNeverGetsQuantity() {
        for boundary in ["DATE 2026-05-04", "MEMBER", "SUBTOTAL 7.00", "UNPRICED DIFFERENT ITEM"] {
            let p = ReceiptParser.parse(source("COSTCO\n2 X 3.50\n" + boundary + "\nBREAD 7.00\nHST 7.00"))
            XCTAssertTrue(p.lines.allSatisfy { $0.quantity == nil })
        }
    }
    func testGeometricRateWithMatchingPrintedExtensionLinksSources() throws {
        let s = try [box("COSTCO", x: 0.1, y: 0.9), box("0.375 KG @ 8.00", x: 0.1, y: 0.7), box("PEARS 3.00", x: 0.1, y: 0.67)]
        let p = ReceiptParser.parse(s)
        XCTAssertEqual(p.lines.first?.quantity, ExactInput.decimal("0.375"))
        XCTAssertEqual(p.lines.first?.sourceLineIDs, [s[1].id, s[2].id])
    }
    func testDetachedPrintedAmountPairsOnlyWithUniqueGeometry() throws {
        let s = try [box("T&T", x: 0.1, y: 0.9), box("TEA", x: 0.1, y: 0.7), box("4.00", x: 0.7, y: 0.685, width: 0.1)]
        let p = ReceiptParser.parse(s)
        XCTAssertEqual(p.lines.first?.description, "TEA")
        XCTAssertEqual(p.lines.first?.amount, 400)
        XCTAssertEqual(Set(p.lines.first?.sourceLineIDs ?? []), Set([s[1].id, s[2].id]))
        XCTAssertEqual(Set(ReceiptParser.interpretationRows(ReceiptParser.rows(s), knownRetailer: true).flatMap(\.ids)), Set(s.map(\.id)))
    }
    func testDetachedNumericDescriptionUnknownAndQuantityRemainUnpaired() throws {
        for name in ["1045 TEA", "2 X 3.00"] {
            let s = try [box("NOFRILLS", x: 0.1, y: 0.9), box(name, x: 0.1, y: 0.7), box("4.00", x: 0.7, y: 0.685, width: 0.1)]
            XCTAssertTrue(ReceiptParser.parse(s).lines.isEmpty)
        }
        let s = try [box("UNKNOWN MART", x: 0.1, y: 0.9), box("TEA", x: 0.1, y: 0.7), box("4.00", x: 0.7, y: 0.685, width: 0.1)]
        XCTAssertTrue(ReceiptParser.parse(s).lines.isEmpty)
    }
    func testAmbiguousNeighborPricesStayVisible() throws {
        let s = try [box("T&T", x: 0.1, y: 0.9), box("TEA", x: 0.1, y: 0.7), box("4.00", x: 0.7, y: 0.686, width: 0.1), box("5.00", x: 0.7, y: 0.714, width: 0.1)]
        XCTAssertTrue(ReceiptParser.parse(s).lines.isEmpty)
        XCTAssertEqual(ReceiptParser.interpretationRows(ReceiptParser.rows(s), knownRetailer: true).flatMap(\.ids).count, s.count)
    }
    func testWrappedAndRepeatedRowsDoNotStealPrices() {
        let s = source("COSTCO\nORGANIC\nALMOND MILK 5.00\nALMOND MILK 5.00\nTOTAL 10.00")
        let p = ReceiptParser.parse(s)
        XCTAssertEqual(p.lines.map(\.description), ["ALMOND MILK", "ALMOND MILK"])
        XCTAssertTrue(p.issues.contains { $0.code == "unpriced_source_row" && $0.sourceLineIDs == [s[1].id] })
        XCTAssertEqual(p.issues.last?.sourceLineIDs, s.map(\.id))
    }
    func testDiscountTaxDepositAndPrintedSignsRemainExact() {
        let p = ReceiptParser.parse(source("COSTCO\nTEA 7.00\nCOUPON 1.00-\nSUBTOTAL 6.00\nHST 0.78\nDEPOSIT 0.10\nTOTAL 6.88\nDEBIT 6.88\nCHANGE 0.00"))
        XCTAssertEqual(p.lines.map(\.kind), ["purchase", "discount", "tax", "deposit"])
        XCTAssertEqual(p.lines.map(\.amount), [700, -100, 78, 10])
        XCTAssertEqual(p.total, 688)
        XCTAssertEqual(ReceiptParser.parse(source("COSTCO\nCOUPON 1.00")).lines.first?.amount, 100)
        XCTAssertTrue(ReceiptParser.parse(source("COSTCO\nCOUPON 1.00")).issues.contains { $0.code == "adjustment_sign_check" })
    }
    func testContradictoryTotalsAndSubtotalsStayUnknown() {
        let s = source("COSTCO\nTEA 3.00\nSUBTOTAL 3.00\nSUBTOTAL 4.00\nTOTAL 3.00\nTOTAL 4.00")
        let p = ReceiptParser.parse(s)
        XCTAssertNil(p.total); XCTAssertNil(p.subtotal)
        XCTAssertTrue(p.issues.contains { $0.code == "total_conflicting" && Set($0.sourceLineIDs) == Set([s[4].id, s[5].id]) })
        XCTAssertEqual(ReceiptParser.parse(source("COSTCO\nTOTAL 3.00\nTOTAL 3.00")).total, 300)
    }
    func testMultipleAmountsInvalidateEvenAnEarlierClearTotal() {
        for text in ["TOTAL 4.00\nTOTAL 4.00 5.00", "SUBTOTAL 4.00\nSUBTOTAL 4.00 5.00"] {
            let p = ReceiptParser.parse(source("COSTCO\nTEA 4.00\n" + text))
            XCTAssertNil(p.total); XCTAssertNil(p.subtotal)
            XCTAssertTrue(p.issues.contains { $0.code == "summary_amount_ambiguous" })
        }
    }
    func testDecoratedDetachedTotalDoesNotUseTenderAsEvidence() throws {
        let s = try [box("T&T", x: 0.1, y: 0.9), box("TEA 4.00", x: 0.1, y: 0.7), box("** TOTAL", x: 0.1, y: 0.5), box("4.00", x: 0.7, y: 0.485, width: 0.1), box("DEBIT 4.00", x: 0.1, y: 0.3)]
        XCTAssertEqual(ReceiptParser.parse(s).total, 400)
        XCTAssertNil(ReceiptParser.parse(source("COSTCO\nTEA 4.00\nDEBIT 4.00")).total)
    }
    func testHeaderTotalWithoutAmountDoesNotEndPurchases() {
        let p = ReceiptParser.parse(source("COSTCO\nTOTAL\nTEA 4.00\nTOTAL 4.00\nTOTAL SAVINGS 1.00"))
        XCTAssertEqual(p.lines.count, 1); XCTAssertEqual(p.total, 400)
    }
    func testMatchingTotalNeverConfirmsSource() throws {
        let s = source("COSTCO CAD\n2026-10-08\nTEA 4.00\nTOTAL 4.00")
        let extraction = try ReceiptParser.extraction(OCRResult(lines: s, revision: 3))
        let draft = ReceiptReviewDraft(parsed: ReceiptParser.parse(s))
        XCTAssertFalse(draft.canFinalize)
        XCTAssertFalse(draft.sourceChecked)
        XCTAssertTrue(extraction.issues.contains { $0.code == "source_review_required" })
        XCTAssertEqual(extraction.rawOCR, s)
    }
    func testStructuredPrintedMetadataPreservesDescriptionAndSource() throws {
        let observations = source("COSTCO CAD\n123456 SOAP 2 X 3.50 7.00 H\nTOTAL 7.00")
        let parsed = ReceiptParser.parse(observations)
        let line = try XCTUnwrap(parsed.lines.first)
        XCTAssertEqual(line.description, "123456 SOAP 2 X 3.50")
        XCTAssertEqual(line.sku, "123456")
        XCTAssertEqual(line.unitPrice, 350)
        XCTAssertEqual(line.taxMarker, "H")
        XCTAssertEqual(line.sourceLineIDs, [observations[1].id])
        XCTAssertEqual(parsed.fields().items.first?.unitPrice?.minorUnits, 350)
        XCTAssertEqual(parsed.fields().items.first?.sku, "123456")
    }
    func testTwoDecimalWeightIsNotMistakenForMoney() throws {
        let parsed = ReceiptParser.parse(source("COSTCO CAD\n123456 PEARS 1.25 KG @ 8.00 10.00\nTOTAL 10.00"))
        let line = try XCTUnwrap(parsed.lines.first)
        XCTAssertEqual(line.quantity, ExactInput.decimal("1.25"))
        XCTAssertEqual(line.unit, "KG")
        XCTAssertEqual(line.unitPrice, 800)
        XCTAssertEqual(line.amount, 1000)
        XCTAssertEqual(parsed.fields().items.first?.unit, "KG")
    }
    func testSeparateRateRetainsUnitAndPrintedUnitPrice() throws {
        let observations = try [box("COSTCO CAD", x: 0.1, y: 0.9), box("1.25 KG @ 8.00", x: 0.1, y: 0.7), box("PEARS 10.00", x: 0.1, y: 0.67)]
        let line = try XCTUnwrap(ReceiptParser.parse(observations).lines.first)
        XCTAssertEqual(line.unit, "KG"); XCTAssertEqual(line.unitPrice, 800)
        XCTAssertEqual(line.quantity, ExactInput.decimal("1.25"))
        XCTAssertEqual(line.sourceLineIDs, [observations[1].id, observations[2].id])
    }
    func testPrintedTaxPercentIsNotMoneyAndZeroRateSurvives() throws {
        for rate in ["13.00", "0"] {
            let p = ReceiptParser.parse(source("COSTCO CAD\nSOAP 4.00\nSUBTOTAL 4.00\nHST " + rate + "% 0.52\nTOTAL 4.52"))
            let tax = try XCTUnwrap(p.lines.first { $0.kind == "tax" })
            XCTAssertEqual(tax.amount, 52)
            XCTAssertEqual(tax.rate, try ReceiptDecimal(coefficient: rate == "0" ? 0 : 1300, scale: rate == "0" ? 2 : 4))
            XCTAssertEqual(p.fields().adjustments.first?.rate, tax.rate)
        }
    }
    func testDecimalCommaRequiresPrintedSeparatorAndPreservesSigns() {
        XCTAssertEqual(ReceiptParser.parse(source("COSTCO\nSOAP 4,25\nTOTAL 4,25")).total, 425)
        XCTAssertEqual(ReceiptParser.parse(source("COSTCO\nSOAP 4.25\nCOUPON 0,25-\nTOTAL 4,00")).lines.last?.amount, -25)
        for amount in ["425", "4,250", "4 25", "4,,25"] {
            XCTAssertNil(ReceiptParser.parse(source("COSTCO\nTOTAL " + amount)).total)
        }
        let uncertain = ReceiptParser.parse(source("COSTCO\nTOTAL 4,25-"))
        XCTAssertNil(uncertain.total)
        XCTAssertTrue(uncertain.issues.contains { $0.code == "negative_summary_check_source" })
        XCTAssertEqual(ReceiptParser.parse(source("COSTCO\nTOTAL -4.25")).total, -425)
    }
    func testExplicitCurrencyAndConflictsDoNotUsePricedProductNames() {
        XCTAssertEqual(ReceiptParser.parse(source("COSTCO USD\nSOAP 4.00")).currency?.code, "USD")
        XCTAssertNil(ReceiptParser.parse(source("COSTCO\nUSD SOAP 4.00\nTOTAL 4.00")).currency)
        XCTAssertEqual(ReceiptParser.parse(source("COSTCO\nCAD$ 8.25")).currency?.code, "CAD")
        XCTAssertEqual(ReceiptParser.parse(source("COSTCO\nCAD$ |8.25")).currency?.code, "CAD")
        XCTAssertNil(ReceiptParser.parse(source("COSTCO\nCAD SOAP 8.25")).currency)
        let mixed = ReceiptParser.parse(source("COSTCO CAD\nCURRENCY USD\nSOAP 4.00"))
        XCTAssertNil(mixed.currency)
        XCTAssertTrue(mixed.issues.contains { $0.code == "currency_conflicting" })
        XCTAssertNil(ReceiptParser.parse(source("COSTCO\nSOAP $4.00")).currency)
    }
    func testNumericPromotionCodeDoesNotInventAdjustmentMeaning() {
        for text in ["999999/654321 1.00-", "999999/123456 1.00", "999999/123456 100-", "123456 1.00-"] {
            let parsed = ReceiptParser.parse(source("COSTCO\n123456 SOAP 4.00\n" + text))
            XCTAssertEqual(parsed.lines.count, 1)
            XCTAssertTrue(parsed.issues.contains { $0.code == "unpaired_amount" || $0.code == "amount_unparsed_check_source" || $0.code == "source_review_required" })
        }
    }
    func testLegacyParsedLineDecodesWithoutNewMetadata() throws {
        let data = Data("{\"kind\":\"purchase\",\"description\":\"FICTIONAL SOAP\",\"amount\":400,\"sourceLineIDs\":[],\"id\":\"00000000-0000-0000-0000-000000000001\"}".utf8)
        let line = try JSONDecoder().decode(ParsedReceipt.Line.self, from: data)
        XCTAssertNil(line.sku); XCTAssertNil(line.unitPrice); XCTAssertNil(line.taxMarker); XCTAssertNil(line.rate); XCTAssertNil(line.unit)
    }

}

extension ReceiptRetailerParserTests {
    private func detachedColumn(offset: Double = -0.014) throws -> [ReceiptOCRLine] {
        var source = [try box("FICTIONAL MARKET", x: 0.1, y: 0.90)]
        for (index, name) in ["GREEN TEA", "红茶", "OAT MILK"].enumerated() {
            let y = 0.76 - Double(index) * 0.052
            source.append(try box(name, x: 0.1, y: y))
            source.append(try box(index == 2 ? "3.75" : "2.50", x: 0.72, y: y + offset, width: 0.12))
        }
        return source
    }

    func testConsistentDetachedColumnPreservesRepeatedPricesAndGeometry() throws {
        for offset in [-0.014, 0.014] {
            let s = try detachedColumn(offset: offset)
            let parsed = ReceiptParser.parse(Array(s.reversed()))
            XCTAssertEqual(parsed.lines.map(\.description), ["GREEN TEA", "红茶", "OAT MILK"])
            XCTAssertEqual(parsed.lines.map(\.amount), [250, 250, 375])
            XCTAssertEqual(parsed.lines.map(\.sourceLineIDs), [1, 3, 5].map { [s[$0].id, s[$0 + 1].id] })
            XCTAssertNil(parsed.currency)
            XCTAssertNil(parsed.total)
        }
    }

    func testMissingOrInconsistentPriceBreaksColumnEvidence() throws {
        let s = try detachedColumn()
        var missing = s
        missing.remove(at: 4)
        var drift = s
        drift[4] = try box("2.50", x: 0.52, y: 0.694, width: 0.12)
        var interrupted = s
        interrupted.insert(try box("MEMBER", x: 0.1, y: 0.73), at: 3)
        var summary = s
        summary[5] = try box("TOTAL", x: 0.1, y: 0.656)
        for values in [missing, drift, interrupted, summary] {
            let parsed = ReceiptParser.parse(values)
            XCTAssertTrue(parsed.lines.isEmpty)
            let rows = ReceiptParser.interpretationRows(ReceiptParser.rows(values), knownRetailer: false)
            XCTAssertEqual(rows.flatMap(\.ids).count, values.count)
            XCTAssertEqual(Set(rows.flatMap(\.ids)), Set(values.map(\.id)))
        }
    }

    func testVisionClipsPartialTextWithoutShiftingItsCenterInward() throws {
        let box = try XCTUnwrap(ReceiptRecognitionJob.visibleBox(CGRect(x: -0.02, y: -0.01, width: 0.2, height: 0.04)))
        XCTAssertEqual(box.width, 0.18, accuracy: 0.0001)
        XCTAssertEqual(box.height, 0.03, accuracy: 0.0001)
        XCTAssertNil(ReceiptRecognitionJob.visibleBox(CGRect(x: -0.3, y: 0, width: 0.2, height: 0.1)))
    }
}

extension ReceiptRetailerParserTests {
    func testReviewSeparatesVerifiedRatesAndKeepsPrintedDescription() throws {
        for suffix in ["2 × 3.50", "2x3.50", "2 @ $3.50", "2 X 3,50"] {
            let label = "123456 APPLE JUICE " + suffix
            let rows = source("COSTCO CAD\n" + label + " 7.00 H")
            let parsed = ReceiptParser.parse(rows)
            let line = try XCTUnwrap(ReceiptReviewDraft(parsed: parsed).lines.first)
            XCTAssertEqual(line.name, "123456 APPLE JUICE")
            XCTAssertEqual(line.sku, "123456")
            XCTAssertEqual(line.taxMarker, "H")
            XCTAssertEqual(line.unitPriceText, "3.50")
            XCTAssertEqual(line.quantity, "2")
            XCTAssertEqual(line.sourceLineIDs, [rows[1].id])
            XCTAssertEqual(parsed.lines.first?.description, label)
        }
    }

    func testPackSizesRemainPartOfProductNames() throws {
        for name in ["WATER 2×500ml", "2 X 500 ML JUICE", "SNACK 3x100G", "SODA 6 × 12 OZ"] {
            let line = try XCTUnwrap(ReceiptParser.parse(source(name + " 4.00")).lines.first)
            XCTAssertEqual(line.reviewName, name)
            XCTAssertNil(line.quantity)
            XCTAssertNil(line.unitPrice)
            XCTAssertEqual(line.amount, 400)
        }
    }

    func testMetricCommaWeightAndMismatchedUnits() throws {
        let parsed = ReceiptParser.parse(source("PEARS 0,375kg @ 8,00/kg 3,00"))
        let item = try XCTUnwrap(parsed.lines.first)
        XCTAssertEqual(item.quantity, ExactInput.decimal("0.375"))
        XCTAssertEqual(item.unit, "KG")
        XCTAssertEqual(item.unitPrice, 800)
        XCTAssertEqual(item.reviewName, "PEARS")
        for text in ["PEARS 0.375 KG @ 8.00", "PEARS 0.375 KG @ 8.00/LB 3.00",
                     "SOAP 2×3.50", "SOAP 2×3.50 8.00", "SOAP 2 X 2 X 3.50 7.00"] {
            let result = ReceiptParser.parse(source(text))
            XCTAssertTrue(result.lines.isEmpty, text)
            XCTAssertTrue(result.issues.contains { ["extension_missing", "item_amount_ambiguous"].contains($0.code) })
        }
    }

    func testSplitDiscountSignsAndExplicitScope() throws {
        let rows = source("COSTCO CAD\n123456 SOAP 9.00\nCOUPON SKU 123456 - 1.00\nORDER DISCOUNT 0.50 −\nRABAIS 0,25-\nCOUPON 0.75")
        let parsed = ReceiptParser.parse(rows)
        XCTAssertEqual(parsed.lines.map(\.amount), [900, -100, -50, -25, 75])
        XCTAssertEqual(parsed.lines.map(\.kind), ["purchase", "discount", "discount", "discount", "other"])
        let item = try XCTUnwrap(parsed.lines.first)
        XCTAssertEqual(parsed.lines.map(\.discountScope), [nil, .item(item.id), .subtotal, nil, nil])
        XCTAssertTrue(parsed.issues.contains { $0.code == "adjustment_sign_check" })
    }

    func testTaxLegendAndSalesTaxRetainExplicitRates() throws {
        let parsed = ReceiptParser.parse(source("SOAP 10.00 H\nH=HST 13% 1.30\nSALES TAX 7,50% 0.75"))
        XCTAssertEqual(parsed.lines.map(\.kind), ["purchase", "tax", "tax"])
        XCTAssertEqual(parsed.lines.map(\.rate), [nil, ExactInput.decimal("0.13"), ExactInput.decimal("0.0750")])
        XCTAssertEqual(parsed.lines.map(\.amount), [1000, 130, 75])
    }
}
