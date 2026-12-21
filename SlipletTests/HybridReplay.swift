#if targetEnvironment(simulator) && DEBUG
import Foundation
@testable import Sliplet

/// Evaluation only. No reference labels or other reader's output enter routing.
enum HybridReplay {
    static func band(_ lines: [ReceiptOCRLine], size: CGSize) -> ReplayBand? {
        let parsed = ReceiptParser.parse(lines)
        let rows = ReceiptParser.rows(lines)
        let totals = rows.filter { ReceiptParser.summaryLabel($0.text)?.kind == .total }
        let unpaired = Set(parsed.issues.filter { $0.code == "unpaired_amount" }.flatMap(\.sourceLineIDs))
        let row: ReceiptParser.Row
        let total = parsed.total == nil && totals.count == 1
        if total {
            row = totals[0]
        } else if let price = rows.first(where: { !unpaired.isDisjoint(with: $0.ids)
            && ReceiptParser.monetaryTokens($0.text).count == 1
            && ($0.parts.first?.boundingBox?.x ?? 0) >= 0.45 }) {
            row = price
        } else { return nil }
        guard row.height > 0, size.width > 0, size.height > 0 else { return nil }
        let h = min(0.22, max(0.08, row.height * 7))
        let rect = CGRect(x: 0, y: (1 - row.center - h / 2) * size.height,
                          width: size.width, height: h * size.height).integral
            .intersection(CGRect(origin: .zero, size: size))
        guard !rect.isEmpty else { return nil }
        return ReplayBand(rect: rect, anchorIDs: row.ids, isTotal: total)
    }

    static func fields(_ lines: [ReceiptOCRLine]) -> ReceiptFields {
        ReceiptReviewDraft(parsed: ReceiptParser.parse(lines), useDefaultCurrency: true).fields
    }

    struct Candidate {
        var fields: ReceiptFields
        var conflicts = 0
        var sources: [UUID] = []
    }

    static func merge(_ primary: [ReceiptOCRLine], _ secondary: [ReceiptOCRLine],
                      band: ReplayBand?, regionOnly: Bool) -> Candidate {
        let first = ReceiptParser.parse(primary)
        let second = ReceiptParser.parse(secondary)
        var result = Candidate(fields: fields(primary))
        let extra = fields(secondary)
        let issues = Set((first.issues + second.issues).map(\.code))
        if !regionOnly {
            if result.fields.merchant == nil, !issues.contains("merchant_conflicting") {
                result.fields.merchant = extra.merchant
            }
            if result.fields.purchaseDate == nil, issues.isDisjoint(with: ["date_conflicting", "date_order_check"]) {
                result.fields.purchaseDate = extra.purchaseDate
            }
        }
        if let a = first.total, let b = second.total, a != b { result.conflicts += 1 }
        guard let band, result.fields.currency == extra.currency,
              !issues.contains("currency_conflicting"),
              let anchor = ReceiptParser.rows(primary).first(where: { $0.ids == band.anchorIDs }) else { return result }
        let nearby = ReceiptParser.rows(secondary).filter {
            $0.height > 0 && abs($0.center - anchor.center) <= min(anchor.height, $0.height) * 0.75
        }
        guard nearby.count == 1, let row = nearby.first else { return result }
        if band.isTotal {
            guard first.total == nil, let total = extra.total,
                  issues.isDisjoint(with: ["total_conflicting", "summary_amount_ambiguous", "negative_summary_check_source"]),
                  ReceiptParser.first(#"[\d()|+\-−]"#, anchor.text) == nil,
                  ReceiptParser.summaryLabel(row.text)?.kind == .total,
                  ReceiptParser.summaryAmountSyntaxIsClear(row.text),
                  ReceiptParser.firstPrintedMoney(row.text) == total.minorUnits else { return result }
            result.fields.total = total
        } else {
            // A standalone price must agree exactly. Never add a second item on
            // an occupied row, even when two products happen to cost the same.
            guard ReceiptParser.first(#"^\$?\d+[.,]\d{2}$"#, anchor.text) != nil,
                  let amount = ReceiptParser.firstPrintedMoney(anchor.text), amount > 0,
                  let item = extra.items.first(where: { $0.sourceLineIDs == row.ids }),
                  let price = item.amount else { return result }
            guard price.minorUnits == amount else { result.conflicts += 1; return result }
            let used = Set(first.lines.flatMap(\.sourceLineIDs))
            guard !primary.contains(where: { line in
                guard used.contains(line.id), let box = line.boundingBox else { return false }
                return abs(box.y + box.height / 2 - anchor.center) <= anchor.height
            }) else { return result }
            result.fields.items.append(item)
        }
        result.sources = anchor.ids + row.ids
        return result
    }
}
#endif
