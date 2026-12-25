#if DEBUG && targetEnvironment(simulator)
import XCTest
@testable import Sliplet

/// Freeze the first pass before grouping. Keep the projected boxes, not the photo raster.
struct ReceiptSourceSnapshot {
    /// Ranges use the source line's UTF-16 offsets, like the parser's regex matches.
    struct Token: Identifiable {
        struct ID: Hashable, Codable {
            let lineID: UUID
            let range: NSRange
        }
        let id: ID
        let text: Substring
    }

    struct Price: Identifiable {
        struct ID: Hashable, Codable {
            let lineID: UUID
            let range: NSRange
        }
        let id: ID
        let tokenID: Token.ID
        let rowRange: NSRange
        let raw: Substring
        let minorUnits: Int64
    }

    /// Leave both sides unresolved on conflict, regardless of proposal order.
    static func uniquePrices(_ proposals: [Token.ID: Set<Price.ID>]) -> [Token.ID: Price.ID] {
        var owners = [Price.ID: Int]()
        for choices in proposals.values {
            for choice in choices { owners[choice, default: 0] += 1 }
        }
        return proposals.compactMapValues { choices in
            guard choices.count == 1, let choice = choices.first, owners[choice] == 1 else { return nil }
            return choice
        }
    }

    struct Row {
        struct Span: Equatable, Codable {
            let tokenID: Token.ID
            let range: NSRange
        }
        let source: ReceiptParser.Row
        let spans: [Span]

        func prices() throws -> [Price] {
            var index = 0
            var result = [Price]()
            for match in ReceiptParser.monetaryTokens(source.text) {
                let range = match.range
                while index < spans.count && NSMaxRange(spans[index].range) <= range.location { index += 1 }
                guard index < spans.count, NSIntersectionRange(spans[index].range, range) == range,
                      let bounds = Range(range, in: source.text) else { throw ReceiptValidationError.invalidEvidence }
                let span = spans[index]
                let raw = source.text[bounds]
                guard let amount = ReceiptParser.printedMoney(String(raw)) else { continue }
                let start = span.tokenID.range.location + (range.location - span.range.location)
                let id = Price.ID(lineID: span.tokenID.lineID, range: NSRange(location: start, length: range.length))
                result.append(Price(id: id, tokenID: span.tokenID, rowRange: range, raw: raw, minorUnits: amount))
            }
            return result
        }
    }

    /// Map parser UTF-16 offsets back to the pass without searching for repeated text.
    func linkedRows() throws -> [Row] {
        let byLine = Dictionary(grouping: tokens, by: { $0.id.lineID })
        var remaining = Set(pass.lines.map(\.id))
        let rows = try ReceiptParser.rows(pass.lines).map { row -> Row in
            guard row.ids == row.parts.map(\.id), row.text == row.parts.map(\.text).joined(separator: " ") else {
                throw ReceiptValidationError.invalidEvidence
            }
            var offset = 0
            var spans = [Row.Span]()
            for part in row.parts {
                guard remaining.remove(part.id) != nil else { throw ReceiptValidationError.invalidEvidence }
                for token in byLine[part.id] ?? [] {
                    let local = token.id.range
                    let range = NSRange(location: offset + local.location, length: local.length)
                    spans.append(.init(tokenID: token.id, range: range))
                }
                offset += part.text.utf16.count + 1 // Parser inserts one space between parts.
            }
            return Row(source: row, spans: spans)
        }
        guard remaining.isEmpty else { throw ReceiptValidationError.invalidEvidence }
        return rows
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
    func testDistinctPriceSpansInsideOneToken() throws {
        let line = ReceiptOCRLine(id: UUID(), text: "茶🍵  A:3.45/3.45 5.00% 2.00KG", engineConfidence: nil)
        let snapshot = try ReceiptSourceSnapshot(.init(lines: [line], revision: 3, usesLanguageCorrection: false))
        let prices = try snapshot.linkedRows().flatMap { try $0.prices() }
        XCTAssertEqual(prices.map(\.minorUnits), [345, 345])
        XCTAssertEqual(Set(prices.map(\.tokenID)).count, 1)
        XCTAssertEqual(Set(prices.map(\.id)).count, 2)
        for price in prices {
            XCTAssertEqual(price.id.lineID, line.id)
            let bounds = try XCTUnwrap(Range(price.id.range, in: line.text))
            XCTAssertEqual(line.text[bounds], price.raw)
        }
    }

    func testAmbiguousPricesHaveNoOwner() throws {
        let lines = ["TEA 3.45", "TEA 3.45"].map { ReceiptOCRLine(id: UUID(), text: $0, engineConfidence: nil) }
        let snapshot = try ReceiptSourceSnapshot(.init(lines: lines, revision: 3, usesLanguageCorrection: false))
        let rows = try snapshot.linkedRows()
        let ids = try rows.map { try XCTUnwrap($0.prices().first?.id) }
        let a = snapshot.tokens[0].id, b = snapshot.tokens[2].id
        XCTAssertTrue(ReceiptSourceSnapshot.uniquePrices([a: [ids[0]], b: [ids[0]]]).isEmpty)
        XCTAssertTrue(ReceiptSourceSnapshot.uniquePrices([a: Set(ids), b: [ids[1]]]).isEmpty)
        XCTAssertEqual(ReceiptSourceSnapshot.uniquePrices([a: [ids[0]], b: [ids[1]]]), [a: ids[0], b: ids[1]])
    }

    func testRowsKeepRepeatedPurchasesInVisualOrder() throws {
        func part(_ text: String, _ x: Double, _ y: Double) throws -> ReceiptOCRLine {
            ReceiptOCRLine(id: UUID(), text: text, engineConfidence: nil,
                           boundingBox: try ReceiptOCRBox(x: x, y: y, width: 0.2, height: 0.04))
        }
        let lines = try [part("3.45", 0.7, 0.2), part("3.45", 0.7, 0.8),
                         part("茶🍵  TEA ", 0.1, 0.2), part("茶🍵  TEA ", 0.1, 0.8)]
        let snapshot = try ReceiptSourceSnapshot(.init(lines: lines, revision: 3, usesLanguageCorrection: false))
        let rows = try snapshot.linkedRows()
        XCTAssertEqual(rows.map { $0.spans.map(\.tokenID.lineID) },
                       [[3, 3, 1], [2, 2, 0]].map { indices in indices.map { lines[$0].id } })
        XCTAssertEqual(rows.flatMap(\.spans).count, snapshot.tokens.count)
        for row in rows {
            let values = try row.spans.map { span in
                String(row.source.text[try XCTUnwrap(Range(span.range, in: row.source.text))])
            }
            XCTAssertEqual(values, ["茶🍵", "TEA", "3.45"])
            let price = try XCTUnwrap(row.prices().first)
            XCTAssertEqual(price.id.range, NSRange(location: 0, length: 4))
            XCTAssertEqual(price.rowRange, row.spans.last?.range)
            XCTAssertEqual(row.spans.last?.range, ReceiptParser.monetaryTokens(row.source.text).first?.range)
        }
    }

    func testRowsWithoutGeometryKeepBlankSourcesAndInputOrder() throws {
        let lines = ["3.45", "  ", "TEA"].map { ReceiptOCRLine(id: UUID(), text: $0, engineConfidence: nil) }
        let snapshot = try ReceiptSourceSnapshot(.init(lines: lines, revision: 3, usesLanguageCorrection: false))
        let rows = try snapshot.linkedRows()
        XCTAssertEqual(rows.flatMap(\.source.ids), lines.map(\.id))
        XCTAssertEqual(rows.map { $0.spans.count }, [1, 0, 1])
        XCTAssertEqual(rows.flatMap(\.spans).map(\.tokenID), snapshot.tokens.map(\.id))
    }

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
