import Foundation

extension ReceiptParser {
    static func parseWithTotalLocator(_ observations: [ReceiptOCRLine]) -> ParsedReceipt {
        let grouped = locateTotals(rows(observations))
        var parsed = parseRows(observations, grouped: grouped)
        // Card payments can be partial or include tips. Disagreement invites
        // review and never supplies a replacement amount.
        guard let total = parsed.total,
              let anchor = grouped.lastIndex(where: { summaryLabel($0.text)?.kind == .total }) else { return parsed }
        let cards = grouped.dropFirst(anchor + 1).filter {
            first(#"^(?:VISA|MASTERCARD|DEBIT|CREDIT|INTERAC|AMEX|CARD)\b"#, fieldText($0.text)) != nil
                && monetaryTokens($0.text).count == 1
        }
        if cards.count == 1, let card = cards.first,
           let paid = firstPrintedMoney(card.text), paid != total,
           !parsed.issues.contains(where: { $0.code == "card_total_review" }) {
            parsed.issues.append(.init(code: "card_total_review",
                                       sourceLineIDs: grouped[anchor].ids + card.ids, detail: nil))
        }
        return parsed
    }

    /// Work on interpretation rows only. Raw text, boxes and observation IDs remain unchanged.
    static func locateTotals(_ input: [Row]) -> [Row] {
        var rows = input
        var anchors = [Int]()
        for i in rows.indices {
            // Do not reinterpret card terminal or cash settlement slips as sales.
            if first(#"^(?:CASH|VISA|MASTERCARD|DEBIT|CREDIT|CHANGE|TENDER|PAYMENT|PAID)\b"#,
                     fieldText(rows[i].text)) != nil { break }
            let text = rows[i].text
            guard first(#"(?i)T\s*[O0]\s*T|AMOUNT|MONTANT|合計|合计|总计|總計"#, text) != nil else { continue }
            // Only normalize the label. In particular never repair digits inside the amount.
            let canonical = text.replacingOccurrences(
                of: #"(?i)^[\s*:=#•·_]*(?:TOTAL TO PAY|T[O0]TA[1I]|TOTAL(?=：)|GRAND\s*TOTAL|PURCHASE TOTAL|ORDER TOTAL|MONTANT TOTAL|合計|合计|总计|總計)(?=\s|:|：|\$|\*|$)[：:]?"#,
                with: "TOTAL ", options: .regularExpression)
            if canonical != text, summaryLabel(canonical)?.kind == .total,
               summaryAmountSyntaxIsClear(canonical) || monetaryTokens(canonical).isEmpty {
                rows[i].text = canonical
            }
            if let label = summaryLabel(rows[i].text), label.kind == .total,
               first(#"^[\s:*=]*$"#, label.remainder) != nil {
                anchors.append(i)
            }
        }
        guard !anchors.isEmpty, rows.allSatisfy({ $0.height > 0 }) else { return rows }

        // Give a close right-column price a label only when there is no
        // competing amount, product, or payment label at that height.
        var consumed = Set<Int>()
        for i in anchors {
            let label = rows[i]
            guard let right = label.parts.compactMap(\.boundingBox).map({ $0.x + $0.width }).max() else { continue }
            let nearby = [i-1, i+1].filter { j in
                guard rows.indices.contains(j) else { return false }
                let price = rows[j]
                return abs(price.center - label.center) <= 1.75 * min(price.height, label.height)
                    && first(#"^(?:(?:CAD|USD|HKD|EUR|GBP|CNY|JPY)\s+)?\$?\s*\d{1,7}[.,]\d{2}$"#, price.text) != nil
            }
            guard nearby.count == 1, let j = nearby.first, !consumed.contains(j),
                  let left = rows[j].parts.first?.boundingBox?.x, left > right, left >= 0.5,
                  abs(rows[j].center - label.center) <= min(rows[j].height, label.height),
                  summaryAmountSyntaxIsClear(label.text + " " + rows[j].text) else { continue }
            let other = 2 * j - i
            if rows.indices.contains(other), monetaryTokens(rows[other].text).isEmpty {
                let rival = rows[other]
                let gap = abs(rival.center - rows[j].center) / min(rival.height, rows[j].height)
                let distance = abs(label.center - rows[j].center) / min(label.height, rows[j].height)
                guard gap > distance + 0.35 else { continue }
                if gap <= 1.75, first(metadataPattern, fieldText(rival.text)) != nil { continue }
            }
            rows[i].text += " " + rows[j].text
            rows[i].ids += rows[j].ids
            rows[i].parts += rows[j].parts
            consumed.insert(j)
        }
        // A centered amount directly under a heading can overlap its horizontal span.
        // Side-by-side prices continue through ordinary column matching.
        for i in anchors {
            let j = i + 1
            guard rows.indices.contains(j), !consumed.contains(i),
                  let label = rows[i].parts.first?.boundingBox, rows[i].parts.count == 1,
                  let price = rows[j].parts.first?.boundingBox, rows[j].parts.count == 1,
                  first(#"^(?:(?:CAD|USD|HKD|EUR|GBP|CNY|JPY)\s+)?\$?\d{1,7}[.,]\d{2}$"#, rows[j].text) != nil,
                  abs(label.x + label.width / 2 - price.x - price.width / 2) < 0.045,
                  abs(label.x + label.width / 2 - 0.5) < 0.15,
                  rows[i].center - rows[j].center <= min(label.height, price.height) * 1.65 else { continue }
            let adjacent = [i - 1, j + 1].filter { rows.indices.contains($0) }
            guard !adjacent.contains(where: { k in
                let nearby = rows[k]
                let distance = min(abs(nearby.center - rows[i].center), abs(nearby.center - rows[j].center))
                guard distance <= max(nearby.height, price.height) * 1.75 else { return false }
                return monetaryTokens(nearby.text).isEmpty ||
                    first(#"^(?:(?:CAD|USD|HKD|EUR|GBP|CNY|JPY)\s+)?[+($\d-]"#, fieldText(nearby.text)) != nil
            }) else { continue }
            let joined = rows[i].text + " " + rows[j].text
            guard summaryAmountSyntaxIsClear(joined) else { continue }
            rows[i].text = joined
            rows[i].ids += rows[j].ids
            rows[i].parts += rows[j].parts
            consumed.insert(j)
        }
        return rows.indices.compactMap { consumed.contains($0) ? nil : rows[$0] }
    }
}
