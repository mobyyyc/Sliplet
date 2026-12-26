import Foundation

/// IDs are local to one frozen OCR pass. Monetary values are always copied
/// from the printed token. A nearby amount is a review option, not a fact.
struct ReceiptReviewOption: Identifiable, Sendable {
    enum Field: String, CaseIterable, Sendable { case merchant, date, subtotal, total }
    let id: Int
    let field: Field
    let text: String
    let context: String
    let sources: [UUID]
    let amount: Int64?
    let date: ReceiptDate?

    static func build(_ lines: [ReceiptOCRLine], fields: Set<Field>, occupied: Set<UUID>) -> [Self] {
        guard !fields.isEmpty else { return [] }
        var options = [Self]()
        func add(_ field: Field, _ text: String, _ context: String, _ ids: [UUID],
                 amount: Int64? = nil, date: ReceiptDate? = nil) {
            guard fields.contains(field), !text.isEmpty, !ids.isEmpty,
                  options.filter({ $0.field == field }).count < 6,
                  !options.contains(where: { $0.field == field && $0.text == text && $0.sources == ids }) else { return }
            options.append(Self(id: options.count + 1, field: field, text: text,
                                context: String(context.prefix(100)), sources: ids, amount: amount, date: date))
        }
        if fields.contains(.merchant) {
            for line in ReceiptParser.merchantHeadingCandidates(from: lines) {
                add(.merchant, line.text.trimmingCharacters(in: .whitespacesAndNewlines), "header", [line.id])
            }
        }
        guard !fields.isSubset(of: [.merchant]) else { return options }
        let rows = ReceiptParser.rows(lines)
        for (index, row) in rows.enumerated() {
            if fields.contains(.date), row.text.contains(where: \.isNumber) {
                var dates = ReceiptParser.dateCandidates(row.text)
                if dates.contains(where: { $0.1 }), row.text.contains("/") {
                    dates += ReceiptParser.dateCandidates(row.text.replacingOccurrences(of: "/", with: "-"))
                }
                for (date, _) in dates {
                    add(.date, ExactInput.dateText(date), row.text, row.ids, date: date)
                }
            }
            guard fields.contains(.subtotal) || fields.contains(.total),
                  let label = ReceiptParser.summaryLabel(row.text), occupied.isDisjoint(with: row.ids) else { continue }
            let field: Field = label.kind == .subtotal ? .subtotal : .total
            guard fields.contains(field) else { continue }
            func offer(_ printed: String, _ ids: [UUID], _ location: String) {
                guard ReceiptParser.summaryAmountSyntaxIsClear(printed),
                      let amount = ReceiptParser.firstPrintedMoney(printed), amount >= 0 else { return }
                add(field, ExactInput.format(amount), location + " " + printed, ids, amount: amount)
            }
            if !ReceiptParser.monetaryTokens(row.text).isEmpty {
                offer(row.text, row.ids, "same row")
                continue
            }
            guard row.height > 0, let right = row.parts.compactMap(\.boundingBox).map({ $0.x + $0.width }).max() else { continue }
            for j in [index-1, index+1] where rows.indices.contains(j) {
                let price = rows[j]
                guard price.parts.count == 1, let box = price.parts.first?.boundingBox,
                      occupied.isDisjoint(with: price.ids), box.x > right, box.x >= 0.5,
                      abs(price.center - row.center) <= 1.75 * min(row.height, price.height),
                      ReceiptParser.first(#"^\$?\s*\d{1,7}[.,]\d{2}$"#, price.text) != nil else { continue }
                offer(row.text + " " + price.text, row.ids + price.ids, j < index ? "price above" : "price below")
            }
        }
        return options
    }

    static func selected(_ id: Int, for field: Field, from options: [Self]) -> Self? {
        guard id > 0 else { return nil }
        return options.first { $0.field == field && $0.id == id }
    }
}
