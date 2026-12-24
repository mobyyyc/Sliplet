#if DEBUG && targetEnvironment(simulator)
import Foundation
import XCTest
import Vision
@testable import Sliplet

/// Transient stage evidence only. Keys are fixed categories, never receipt content.
struct RecognitionTrace {
    private struct Evidence {
        let name: String
        let amounts: [Int64]
        let total: Bool
        let clear: Bool

        init(_ text: String) {
            name = RecognitionTrace.compact(text)
            amounts = ReceiptParser.monetaryTokens(text).compactMap { token in
                guard let range = Range(token.range, in: text) else { return nil }
                return ReceiptParser.printedMoney(String(text[range]))
            }
            total = ReceiptParser.summaryLabel(text)?.kind == .total
            clear = total && amounts.count == 1 && ReceiptParser.summaryAmountSyntaxIsClear(text)
        }
    }

    private static func compact(_ text: String) -> String {
        text.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func normalized(_ text: String?) -> String {
        (text ?? "").uppercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private(set) var counts = [String: Int]()
    mutating func count(_ key: String, _ n: Int = 1) { counts[key, default: 0] += n }

    // Probe the same SDK configuration without changing the production reader.
    mutating func probeSettings(revision: Int) throws {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let supported = try request.supportedRecognitionLanguages()
        request.recognitionLanguages = ["en-US", "fr-FR", "zh-Hans", "zh-Hant"].filter(supported.contains)
        guard request.revision == revision else { throw ReceiptValidationError.invalidEvidence }
        count("probeHeight.\(request.minimumTextHeight)")
        count("probeLanguages." + request.recognitionLanguages.joined(separator: "+"))
        count("probeAuto.\(request.automaticallyDetectsLanguage)")
    }

    mutating func inspect(_ lines: [ReceiptOCRLine], grouped: [ReceiptParser.Row], parsed: ParsedReceipt,
                          draft: ReceiptReviewDraft, expected: ReceiptFields) throws {
        let rows = ReceiptParser.interpretationRows(grouped, knownRetailer: parsed.merchant != nil)
        let ids = Set(lines.map(\.id))
        let fields = draft.fields
        guard ids.count == lines.count,
              grouped.flatMap(\.ids).count == ids.count, Set(grouped.flatMap(\.ids)) == ids,
              Set(rows.flatMap(\.ids)) == ids,
              parsed.lines.allSatisfy({ !$0.sourceLineIDs.isEmpty && ids.isSuperset(of: $0.sourceLineIDs) }),
              parsed.issues.allSatisfy({ ids.isSuperset(of: $0.sourceLineIDs) }) else {
            throw ReceiptValidationError.invalidEvidence
        }
        count("observations", ids.count)
        count("boxes", lines.compactMap(\.boundingBox).count)
        count("confidence", lines.compactMap(\.engineConfidence).count)
        count("groupedRows", grouped.count)
        count("interpretedRows", rows.count)
        count("defaultCurrency", draft.currencyOrigin == .defaultCAD ? 1 : 0)
        count("balanced", draft.reconciliation.difference == 0 ? 1 : 0)
        do { try fields.validate() } catch { count("invalidDraft") }
        let products = parsed.lines.filter { $0.kind == "purchase" }
        if products.map(\.id) != fields.items.map(\.id) { count("draftItemIDsChanged") }
        for (p, item) in zip(products, fields.items) {
            if p.amount != item.amount?.minorUnits { count("draftPriceChanged") }
        }
        if parsed.total != fields.total?.minorUnits { count("draftTotalChanged") }

        let raw = lines.map { Evidence($0.text) }
        let initial = grouped.map { Evidence($0.text) }
        let final = rows.map { Evidence($0.text) }
        if let total = expected.total, total.currency.minorUnitScale == 2 {
            let amount = total.minorUnits
            if fields.total == total {
                count("total.exact")
            } else if fields.total?.minorUnits == amount {
                count("total.currency")
            } else if parsed.total == amount {
                count("total.draft")
            } else if final.contains(where: { $0.clear && $0.amounts.contains(amount) }) {
                count("total.clearCandidate")
            } else if final.contains(where: { $0.total && $0.amounts.contains(amount) }) {
                count("total.unclearCandidate")
            } else if initial.contains(where: { $0.total && $0.amounts.contains(amount) }) {
                count("total.lostAfterGrouping")
            } else if final.contains(where: { $0.amounts.contains(amount) }) {
                count(final.contains(where: \.total) ? "total.separateLabel" : "total.noLabel")
            } else if (raw + initial).contains(where: { $0.amounts.contains(amount) }) {
                count("total.tokenLost")
            } else {
                count("total.noToken")
            }
        } else { count("total.unscorable") }

        // Consume strict matches first. Alternative evidence is only a search clue.
        var remaining = fields.items
        var seen = Set<String>()
        for item in expected.items {
            guard let amount = item.amount, !Self.normalized(item.description).isEmpty,
                  amount.currency.minorUnitScale == 2 else { count("item.unscorable"); continue }
            let name = Self.normalized(item.paperName)
            let value = amount.minorUnits
            if !seen.insert("\(name)|\(amount.currency.code)|\(value)").inserted { count("repeatReference") }
            if let i = remaining.firstIndex(where: { Self.normalized($0.paperName) == name && $0.amount == amount }) {
                remaining.remove(at: i)
                count("item.exact")
                continue
            }
            let needle = Self.compact(name)
            let hasName: (Evidence) -> Bool = { !needle.isEmpty && $0.name.contains(needle) }
            let hasPrice: (Evidence) -> Bool = { $0.amounts.contains(value) }
            let pair: (Evidence) -> Bool = { hasName($0) && hasPrice($0) }
            if raw.contains(where: hasName) { count("missRawName") }
            if raw.contains(where: hasPrice) { count("missRawPrice") }
            if raw.contains(where: pair) { count("missRawPair") }
            if initial.contains(where: pair) { count("missGroupedPair") }
            if final.filter(hasPrice).count > 1 { count("missRepeatedPriceRows") }
            if fields.items.contains(where: { $0.amount == amount && Self.compact($0.paperName) == needle }) {
                count("item.formatOrRepeatedPair")
            } else if final.contains(where: pair) {
                count("item.sameRow")
            } else if (raw + initial).contains(where: pair) {
                count("item.pairLost")
            } else if final.contains(where: hasName) {
                let priceRows = final.indices.filter { hasPrice(final[$0]) }
                count(priceRows.isEmpty ? "item.nameOnly" : "item.separate")
                if priceRows.count == 1, let i = priceRows.first, final.filter(hasName).count == 1,
                   final.indices.contains(where: { abs(i - $0) == 1 && hasName(final[$0]) }) {
                    count("uniqueAdjacentRows")
                }
            } else if !needle.isEmpty && zip(final, final.dropFirst()).contains(where: {
                ($0.name + $1.name).contains(needle)
            }) {
                count("item.wrapped")
            } else {
                count(final.contains(where: hasPrice) ? "item.priceOnly" : "item.neither")
            }
        }
        // Compare surplus outputs to unmatched references with one-to-one price consumption.
        var prices = expected.items.compactMap { $0.amount }
        for item in fields.items {
            if let amount = item.amount, let i = prices.firstIndex(of: amount) {
                prices.remove(at: i)
            } else { count("surplusPrice") }
        }
        for item in remaining {
            let duplicate = fields.items.contains {
                $0.id != item.id && $0.amount == item.amount && Self.normalized($0.paperName) == Self.normalized(item.paperName)
            }
            count(duplicate ? "extra.repeated" : "extra.other")
        }
    }
}

final class RecognitionTraceTests: XCTestCase {
    func testSeparatedPriceIsNotAPair() throws {
        let lines = ["TEA", "3.45"].map { ReceiptOCRLine(id: UUID(), text: $0, engineConfidence: 1) }
        let draft = ReceiptReviewDraft()
        var expected = draft.fields
        expected.items = [ReceiptLine(id: UUID(), description: "TEA",
            amount: ReceiptMoney(minorUnits: 345, currency: .cad), sourceLineIDs: [])]
        var trace = RecognitionTrace()
        try trace.inspect(lines, grouped: ReceiptParser.rows(lines), parsed: ParsedReceipt(),
                          draft: draft, expected: expected)
        XCTAssertEqual(trace.counts["item.separate"], 1)
        XCTAssertEqual(trace.counts["uniqueAdjacentRows"], 1)
        XCTAssertNil(trace.counts["item.exact"])
        XCTAssertThrowsError(try trace.inspect(lines, grouped: [], parsed: ParsedReceipt(),
                                               draft: draft, expected: expected))
    }

    func testRepeatedReferencesCannotReusePrediction() throws {
        let line = ReceiptOCRLine(id: UUID(), text: "TEA 3.45", engineConfidence: 1)
        let parsed = ReceiptParser.parse([line])
        let draft = ReceiptReviewDraft(parsed: parsed, useDefaultCurrency: true)
        var expected = draft.fields
        let copy = try XCTUnwrap(expected.items.first)
        expected.items.append(ReceiptLine(id: UUID(), description: copy.description, amount: copy.amount, sourceLineIDs: []))
        var trace = RecognitionTrace()
        try trace.inspect([line], grouped: ReceiptParser.rows([line]), parsed: parsed, draft: draft, expected: expected)
        XCTAssertEqual(trace.counts["item.exact"], 1)
        XCTAssertEqual(trace.counts["item.formatOrRepeatedPair"], 1)
        XCTAssertEqual(trace.counts["repeatReference"], 1)
    }
}
#endif
