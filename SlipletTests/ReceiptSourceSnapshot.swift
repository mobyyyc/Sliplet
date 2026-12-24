#if DEBUG && targetEnvironment(simulator)
import XCTest
@testable import Sliplet

/// Freeze the first pass before grouping. Keep the projected boxes, not the photo raster.
struct ReceiptSourceSnapshot {
    let pass: ReceiptReadingPass
    let originalBoxes: [UUID: ReceiptOCRBox]

    init(_ pass: ReceiptReadingPass, adjustment: ReceiptPhotoAdjustment = .init(),
         undoDeskew: ((ReceiptOCRBox) throws -> ReceiptOCRBox)? = nil) throws {
        try pass.validate()
        var boxes = [UUID: ReceiptOCRBox]()
        for line in pass.lines {
            guard let box = line.boundingBox else { continue }
            let upright = try undoDeskew?(box) ?? box
            boxes[line.id] = adjustment.isIdentity ? upright : try adjustment.originalBox(upright)
        }
        self.pass = pass
        self.originalBoxes = boxes
    }
}

final class ReceiptSourceSnapshotTests: XCTestCase {
    func testProjectionOrderAndRepeatedText() throws {
        let raw = try ReceiptOCRBox(x: 0.1, y: 0.1, width: 0.2, height: 0.1)
        let upright = try ReceiptOCRBox(x: 0.25, y: 0.25, width: 0.5, height: 0.25)
        let lines = [raw, nil].map { ReceiptOCRLine(id: UUID(), text: " 茶  TEA ", engineConfidence: 0.8, boundingBox: $0) }
        let pass = ReceiptReadingPass(lines: lines, revision: 3, usesLanguageCorrection: false)
        let adjustment = ReceiptPhotoAdjustment(turns: 1, crop: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        let snapshot = try ReceiptSourceSnapshot(pass, adjustment: adjustment) { box in
            XCTAssertEqual(box, raw)
            return upright
        }
        XCTAssertEqual(snapshot.pass, pass)
        XCTAssertEqual(snapshot.originalBoxes[lines[0].id], try adjustment.originalBox(upright))
        XCTAssertNil(snapshot.originalBoxes[lines[1].id])
    }

    func testDuplicateIdentityRejectedBeforeProjection() {
        let line = ReceiptOCRLine(id: UUID(), text: "TEA", engineConfidence: nil)
        XCTAssertThrowsError(try ReceiptSourceSnapshot(.init(lines: [line, line], revision: 3, usesLanguageCorrection: false)))
    }
}
#endif
