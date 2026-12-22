#if DEBUG && targetEnvironment(simulator)
import XCTest
@testable import Sliplet

final class VisionScaleReplayTests: XCTestCase {
    private func fragment(_ x: Double, _ y: Double) throws -> ReceiptOCRLine {
        ReceiptOCRLine(id: UUID(), text: "TEA", engineConfidence: 1,
                       boundingBox: try ReceiptOCRBox(x: x, y: y, width: 0.12, height: 0.02))
    }

    func testOverlapUsesOneCopyAndKeepsRepeatedNames() throws {
        let upper = try fragment(0.2, 0.54), lower = try fragment(0.2, 0.44)
        let stitched = try VisionScaleReplay.stitch(bottom: [fragment(0.2, 0.541), lower],
                                                     top: [upper, fragment(0.2, 0.439)])
        XCTAssertEqual(stitched, [upper, lower])
    }

    func testProjectionPreservesIDsAndRequiresConsistentEvidence() throws {
        var lines = [ReceiptOCRLine]()
        for y in [0.8, 0.7, 0.6] {
            lines += try [fragment(0.1, y), fragment(0.7, y + 0.006)]
        }
        XCTAssertEqual(try VisionScaleReplay.aligned(Array(lines.prefix(4))), Array(lines.prefix(4)))
        let corrected = try VisionScaleReplay.aligned(lines)
        XCTAssertEqual(corrected.map(\.id), lines.map(\.id))
        XCTAssertEqual(corrected.map(\.text), lines.map(\.text))
        XCTAssertEqual(try XCTUnwrap(corrected[0].boundingBox).y,
                       try XCTUnwrap(corrected[1].boundingBox).y, accuracy: 1e-6)
        XCTAssertEqual(lines[0].boundingBox?.y, 0.8)
    }
}
#endif
