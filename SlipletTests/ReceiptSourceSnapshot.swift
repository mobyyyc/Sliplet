#if DEBUG && targetEnvironment(simulator)
import XCTest
@testable import Sliplet

/// Freeze the first pass before grouping. Keep the projected boxes, not the photo raster.
struct ReceiptSourceSnapshot {
    /// Ranges use the source line's UTF-16 offsets, like the parser's regex matches.
    struct Token: Identifiable {
        struct ID: Hashable {
            let lineID: UUID
            let range: NSRange
        }
        let id: ID
        let text: Substring
    }

    let tokens: [Token]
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
        tokens = pass.lines.flatMap { line in
            line.text.split(whereSeparator: \.isWhitespace).map { part in
                let range = NSRange(part.startIndex..<part.endIndex, in: line.text)
                return Token(id: .init(lineID: line.id, range: range), text: part)
            }
        }
        self.pass = pass
        self.originalBoxes = boxes
    }
}

final class ReceiptSourceSnapshotTests: XCTestCase {
    func testExactSourceRangesAcrossUnicodeAndWhitespace() throws {
        let line = ReceiptOCRLine(id: UUID(), text: "  茶🍵\tCafe\u{301}　$3.45\n", engineConfidence: nil)
        let snapshot = try ReceiptSourceSnapshot(.init(lines: [line], revision: 3, usesLanguageCorrection: false))
        XCTAssertEqual(snapshot.tokens.map { String($0.text) }, ["茶🍵", "Cafe\u{301}", "$3.45"])
        XCTAssertEqual(snapshot.tokens.map { $0.id.range.location }, [2, 6, 12])
        for token in snapshot.tokens {
            XCTAssertEqual(token.id.lineID, line.id)
            let range = try XCTUnwrap(Range(token.id.range, in: line.text))
            XCTAssertEqual(Array(line.text[range].utf8), Array(token.text.utf8))
        }
    }

    func testRepeatedAmountsRemainDistinctAndReplayable() throws {
        let lines = ["3.45  3.45", " \t", "", "3.45"].map {
            ReceiptOCRLine(id: UUID(), text: $0, engineConfidence: nil)
        }
        let pass = ReceiptReadingPass(lines: lines, revision: 3, usesLanguageCorrection: false)
        let ids = try ReceiptSourceSnapshot(pass).tokens.map(\.id)
        XCTAssertEqual(ids.map(\.lineID), [lines[0].id, lines[0].id, lines[3].id])
        XCTAssertEqual(Set(ids).count, 3)
        XCTAssertEqual(try ReceiptSourceSnapshot(pass).tokens.map(\.id), ids)
    }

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
