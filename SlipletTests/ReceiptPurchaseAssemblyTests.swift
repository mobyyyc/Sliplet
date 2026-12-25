import XCTest
@testable import Sliplet
final class ReceiptPurchaseAssemblyTests: XCTestCase {
    private func box(_ text: String, _ x: Double, _ y: Double, _ width: Double = 0.3) throws -> ReceiptOCRLine {
        .init(id: UUID(), text: text, engineConfidence: nil,
              boundingBox: try ReceiptOCRBox(x: x, y: y, width: width, height: 0.02))
    }

    func testSidewaysPricesKeepOriginalIDs() throws {
        for reverse in [true, false] {
            var lines = [ReceiptOCRLine]()
            for x in [0.2, 0.29, 0.38, 0.47] {
                for (text, y) in [("TEA", 0.2), ("3.45", 0.7)] {
                    lines.append(.init(id: UUID(), text: text, engineConfidence: nil,
                        boundingBox: try ReceiptOCRBox(x: x, y: reverse ? 0.9 - y : y, width: 0.02, height: 0.1)))
                }
            }
            let purchases = ReceiptParser.parse(lines).lines
            XCTAssertEqual(purchases.map(\.amount), [345,345,345,345])
            XCTAssertEqual(Set(purchases.flatMap(\.sourceLineIDs)), Set(lines.map(\.id)))
        }
    }

    func testBarcodeRunRequiresUniqueDirection() throws {
        let row = try [box("TEA",0.1,0.8), box("1234567890123",0.1,0.775), box("3.45",0.7,0.775,0.1)]
        let ambiguous = try row + [box("BREAD",0.1,0.75)]
        XCTAssertEqual(ReceiptParser.barcodeRows(ReceiptParser.rows(ambiguous)).count, 3)
        let run = try ambiguous + [box("1234567890124",0.1,0.725), box("2.45",0.7,0.725,0.1)]
        let purchases = ReceiptParser.parse(run).lines
        XCTAssertEqual(purchases.map(\.amount), [345,245])
        XCTAssertEqual(purchases.first?.sourceLineIDs.count, 3)
    }

    func testSeparateRateRequiresConsistentPrintedExtension() throws {
        func parse(_ rate: String, _ end: String) throws -> ParsedReceipt {
            try ReceiptParser.parse([box("PEARS",0.1,0.8), box(rate,0.11,0.775), box(end,0.7,0.775,0.15)])
        }
        let weighed = try XCTUnwrap(parse("0.500 kg @ $6.00/kg","H $3.00").lines.first)
        XCTAssertEqual(weighed.unitPrice,600)
        XCTAssertEqual(weighed.amount,300)
        XCTAssertEqual(weighed.sourceLineIDs.count,3)
        let bundle = try XCTUnwrap(parse("123456 4 @2/$3.00","$6.00").lines.first)
        XCTAssertEqual(bundle.quantity?.coefficient,4)
        XCTAssertNil(bundle.unitPrice)
        XCTAssertTrue(try parse("0.500 kg @ $6.00/lb","H $3.00").lines.isEmpty)
        XCTAssertTrue(try parse("123456 4 @2/$3.00","$7.00").lines.isEmpty)
    }

    func testSignedCouponReferencesNearestMatchingPurchase() throws {
        func parse(_ code: String, _ amount: String) throws -> ParsedReceipt {
            try ReceiptParser.parse([box("123456 TEA",0.1,0.85), box("3.00",0.7,0.85,0.1),
                box("123456 TEA",0.1,0.8), box("3.00",0.7,0.8,0.1),
                box(code,0.1,0.775), box(amount,0.7,0.775,0.1)])
        }
        let code = "888888 / 00123456"
        let lines = try parse(code,"1.00-").lines
        XCTAssertEqual(lines.count,3)
        if lines.count == 3 { XCTAssertEqual(lines[2].discountScope, .item(lines[1].id)) }
        XCTAssertEqual(try parse("888888 / 00123457","1.00-").lines.count,2)
        XCTAssertEqual(try parse(code,"4.00-").lines.count,2)
        XCTAssertEqual(try parse(code,"1.00").lines.count,2)
    }
    func testLongSKUDescriptionPairsWithUniquePrintedPrice() throws {
        let s = try [box("COSTCO CAD", 0.1, 0.9), box("123456 FICTIONAL TEA", 0.1, 0.7), box("3.00", 0.7, 0.685, 0.1)]
        let p = ReceiptParser.parse(s)
        XCTAssertEqual(p.lines.count, 1); XCTAssertEqual(p.lines.first?.sku, "123456")
        XCTAssertEqual(p.lines.first?.amount, 300)
        XCTAssertEqual(p.lines.first?.description, "123456 FICTIONAL TEA")
        XCTAssertEqual(Set(p.lines.first?.sourceLineIDs ?? []), Set([s[1].id,s[2].id]))
    }
    func testShortNumericQuantityAndUnknownStoreRemainUnpaired() throws {
        for (store,name) in [("COSTCO","1234 TEA"),("COSTCO","2 TEA"),("UNKNOWN STORE","123456 TEA")] {
            let s = try [box(store,0.1,0.9),box(name,0.1,0.7),box("3.00",0.7,0.685,0.1)]
            XCTAssertTrue(ReceiptParser.parse(s).lines.isEmpty)
        }
    }
    func testCompetingPricesDoNotChooseByReconciliation() throws {
        let s = try [box("COSTCO",0.1,0.9),box("123456 TEA",0.1,0.7),box("3.00",0.7,0.685,0.1),box("4.00",0.7,0.715,0.1),box("TOTAL 3.00",0.1,0.4)]
        XCTAssertTrue(ReceiptParser.parse(s).lines.isEmpty)
    }
    func testSKUAnchoredIndentedContinuationPreservesBothSources() throws {
        let s = try [box("COSTCO CAD",0.1,0.9),box("123456 ORGANIC",0.1,0.7),box("ALMOND MILK 5.00",0.14,0.67)]
        let p = ReceiptParser.parse(s)
        XCTAssertEqual(p.lines.first?.description, "123456 ORGANIC ALMOND MILK")
        XCTAssertEqual(p.lines.first?.amount,500); XCTAssertEqual(p.lines.first?.sku,"123456")
        XCTAssertEqual(p.lines.first?.sourceLineIDs,[s[1].id,s[2].id])
        let rows=ReceiptParser.interpretationRows(ReceiptParser.rows(s),knownRetailer:true)
        XCTAssertEqual(rows.flatMap(\.ids).count,s.count); XCTAssertEqual(Set(rows.flatMap(\.ids)),Set(s.map(\.id)))
    }
    func testFirstLinePriceKeepsIndentedNameAndNextSKUSeparate() throws {
        let lines = try [box("COSTCO",0.1,0.9), box("123456 ORGANIC 5.00 H",0.1,0.7),
                         box("ALMOND MILK",0.14,0.674), box("987654 BREAD 2.00",0.1,0.64)]
        let parsed = ReceiptParser.parse(lines)
        XCTAssertEqual(parsed.lines.map(\.description), ["123456 ORGANIC ALMOND MILK", "987654 BREAD"])
        XCTAssertEqual(parsed.lines.map(\.amount), [500,200])
        XCTAssertEqual(parsed.lines.first?.taxMarker,"H")
        XCTAssertEqual(parsed.lines.flatMap(\.sourceLineIDs), lines.dropFirst().map(\.id))
        for invalid in ["HST", "CASH", "COUPON", "TOTAL", "2 X 3.00", "BREAD 1.00", "SKU 1234"] {
            var changed = lines
            changed[2] = try box(invalid,0.14,0.674)
            XCTAssertEqual(ReceiptParser.parse(changed).lines.first?.description,"123456 ORGANIC",invalid)
        }
    }
    func testContinuationWithDetachedPriceUsesThreeDistinctObservations() throws {
        let lines = try [box("COSTCO",0.1,0.9), box("123456 ORGANIC",0.1,0.7),
                         box("ALMOND MILK",0.14,0.67), box("5.00",0.7,0.657,0.1)]
        let parsed = ReceiptParser.parse(lines)
        XCTAssertEqual(parsed.lines.map(\.description), ["123456 ORGANIC ALMOND MILK"])
        XCTAssertEqual(parsed.lines.first?.amount,500)
        XCTAssertEqual(parsed.lines.flatMap(\.sourceLineIDs), lines.dropFirst().map(\.id))
    }
    func testPriceFlagsRequireARepeatedIndependentColumn() throws {
        let input = try [box("TEA",0.1,0.7), box("B 3.00",0.7,0.704,0.14),
                         box("MILK",0.1,0.6), box("B 4.00",0.7,0.6,0.14)]
        let lines = ReceiptParser.parse(input).lines
        XCTAssertEqual(lines.map(\.description), ["TEA","MILK"])
        XCTAssertEqual(lines.map(\.taxMarker), ["B","B"])
        XCTAssertEqual(lines.flatMap(\.sourceLineIDs), input.map(\.id))
        XCTAssertEqual(ReceiptParser.parse(Array(input.prefix(2))).lines.first?.description,"TEA B")
        var shifted = input
        shifted[3] = try box("B 4.00",0.5,0.6,0.14)
        XCTAssertEqual(ReceiptParser.parse(shifted).lines.first?.description,"TEA B")
        let sizes = try [box("SHIRT",0.1,0.7), box("M 3.00",0.7,0.7,0.14),
                         box("HAT",0.1,0.6), box("M 4.00",0.7,0.6,0.14)]
        XCTAssertEqual(ReceiptParser.parse(sizes).lines.map(\.description),["SHIRT M","HAT M"])
    }
    func testShortProductCodesNeedColumnSupportAndKeepOriginal() throws {
        let input = try [box("4011 FRUIT 1.50",0.1,0.7),box("4321 SOAP 2.00",0.1,0.6),
                         box("2026 CALENDAR 3.00",0.1,0.5),box("1000 ML JUICE 1.00",0.1,0.4)]
        let lines = ReceiptParser.parse(input).lines
        XCTAssertEqual(lines.map(\.sku), ["4011","4321",nil,nil])
        XCTAssertEqual(lines.first?.description,"4011 FRUIT")
        XCTAssertNil(ReceiptParser.parse([input[0]]).lines.first?.sku)
    }
    func testDetachedPriceBetweenTwoIndependentColumns() throws {
        let input = try [box("TEA",0.1,0.75),box("1.00",0.7,0.75,0.1),
                         box("MILK",0.1,0.70),box("2.00",0.7,0.687,0.1),
                         box("SOAP",0.1,0.65),box("3.00",0.7,0.65,0.1)]
        let lines = ReceiptParser.parse(input).lines
        XCTAssertEqual(lines.map(\.amount),[100,200,300])
        XCTAssertEqual(lines.flatMap(\.sourceLineIDs),input.map(\.id))
        var changed = input
        changed[5] = try box("3.00",0.55,0.65,0.1)
        XCTAssertEqual(ReceiptParser.parse(changed).lines.map(\.amount),[100,300])
        changed[5] = input[5]
        changed[4] = try box("TOTAL",0.1,0.65)
        XCTAssertEqual(ReceiptParser.parse(changed).lines.map(\.amount),[100])
    }
    func testUnanchoredOrUnindentedNamesNeverJoin() throws {
        for (head,x) in [("ORGANIC",0.14),("123456 ORGANIC",0.1)] {
            let s = try [box("COSTCO",0.1,0.9),box(head,0.1,0.7),box("MILK 5.00",x,0.67)]
            XCTAssertEqual(ReceiptParser.parse(s).lines.first?.description,"MILK")
        }
    }
    func testSummaryTaxCouponAndNextSKUAreNotContinuations() throws {
        for tail in ["TOTAL 5.00","HST 5.00","COUPON 5.00-","987654 MILK 5.00","DEBIT 5.00"] {
            let s = try [box("COSTCO",0.1,0.9),box("123456 ORGANIC",0.1,0.7),box(tail,0.14,0.67)]
            XCTAssertFalse(ReceiptParser.parse(s).lines.contains{$0.sourceLineIDs.contains(s[1].id)})
        }
    }
    func testRepeatedPurchasesRemainSeparate() throws {
        let s = try [box("COSTCO",0.1,0.9),box("123456 TEA",0.1,0.7),box("3.00",0.7,0.685,0.1),box("123456 TEA",0.1,0.6),box("3.00",0.7,0.585,0.1)]
        let p=ReceiptParser.parse(s); XCTAssertEqual(p.lines.count,2)
        XCTAssertTrue(Set(p.lines[0].sourceLineIDs).isDisjoint(with:p.lines[1].sourceLineIDs))
        XCTAssertEqual(p.lines.map(\.amount),[300,300])
    }
    func testMissingGeometryDoesNotBorrowNextAmount() {
        let s=["COSTCO","123456 TEA","3.00"].map {ReceiptOCRLine(id:UUID(),text:$0,engineConfidence:nil)}
        XCTAssertTrue(ReceiptParser.parse(s).lines.isEmpty)
    }
}
