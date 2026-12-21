#if targetEnvironment(simulator) && DEBUG
import XCTest
@testable import Sliplet

final class HybridReplayTests: XCTestCase {
    private let size = CGSize(width: 1000, height: 1600)

    private func line(_ text: String, _ y: Double, x: Double = 0.1) throws -> ReceiptOCRLine {
        .init(id: UUID(), text: text, engineConfidence: 0.99,
              boundingBox: try ReceiptOCRBox(x: x, y: y, width: 0.18, height: 0.025))
    }

    func testNoSecondPassForResolvedRows() throws {
        let input = try [line("MILK 3.00",0.7), line("TOTAL 3.00",0.3)]
        XCTAssertNil(HybridReplay.band(input, size: size))
        let result = HybridReplay.merge(input, [try line("TOTAL 5.00",0.3)], band: nil, regionOnly: false)
        XCTAssertEqual(result.fields.total?.minorUnits,300)
        XCTAssertEqual(result.conflicts,1)
    }

    func testAnchoredTotalPreservesGeometryAndRejectsTender() throws {
        let input = [try line("TOTAL",0.1)]
        let band = try XCTUnwrap(HybridReplay.band(input, size: size))
        XCTAssertTrue(band.isTotal)
        XCTAssertTrue(band.rect.contains(CGPoint(x:500,y:1420)))
        XCTAssertLessThanOrEqual(band.rect.maxY,size.height)
        let total = try line("TOTAL 3.00",0.1)
        let result = HybridReplay.merge(input,[total],band:band,regionOnly:true)
        XCTAssertEqual(result.fields.total?.minorUnits,300)
        XCTAssertEqual(result.sources,[input[0].id,total.id])
        for bad in [try line("DEBIT 3.00",0.1),try line("TOTAL 3.00",0.6),try line("TOTAL 3.00 4.00",0.1)] {
            XCTAssertNil(HybridReplay.merge(input,[bad],band:band,regionOnly:true).fields.total)
        }
    }

    func testAmbiguousAnchorsAndCropHeaders() throws {
        let primary = try [line("TOTAL", 0.2), line("TOTAL", 0.1)]
        XCTAssertNil(HybridReplay.band(primary, size: size))
        let crop = try [line("ORCHARD MARKET", 0.8), line("2025-03-18", 0.7)]
        let partial = HybridReplay.merge(primary, crop, band: nil, regionOnly: true)
        XCTAssertNil(partial.fields.purchaseDate)
        let full = HybridReplay.merge(primary, crop, band: nil, regionOnly: false)
        XCTAssertNotNil(full.fields.purchaseDate)
        let existing = [try line("2025-04-19", 0.7)]
        let retained = HybridReplay.merge(existing, crop, band: nil, regionOnly: false)
        XCTAssertEqual(retained.fields.purchaseDate, HybridReplay.fields(existing).purchaseDate)
    }

    func testStandalonePriceMustAgree() throws {
        let input = [try line("3.00",0.6,x:0.75)]
        let band = try XCTUnwrap(HybridReplay.band(input,size:size))
        XCTAssertFalse(band.isTotal)
        let good = try line("TEA 3.00",0.6)
        let result = HybridReplay.merge(input,[good],band:band,regionOnly:true)
        XCTAssertEqual(result.fields.items.count,1)
        XCTAssertEqual(result.sources,[input[0].id,good.id])
        let bad = HybridReplay.merge(input,[try line("TEA 4.00",0.6)],band:band,regionOnly:true)
        XCTAssertTrue(bad.fields.items.isEmpty)
        XCTAssertEqual(bad.conflicts,1)
    }
}
#endif
