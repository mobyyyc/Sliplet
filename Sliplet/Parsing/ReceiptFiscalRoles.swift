import Foundation

extension ParsedReceipt {
    /// Evidence only. Never enter the purchase ledger or replace the sale total.
    struct Settlement: Codable, Sendable {
        enum Role: String, Codable, Sendable { case card, cash, payment, change, amount }
        let role: Role
        let amount: Int64
        let sourceLineIDs: [UUID]
    }
}

extension ReceiptParser {
    private static let tenderLabel = #"(?:VISA(?: CREDIT| DEBIT)?|CREDIT/\s*DEBIT CARD/\s*CONTACTLESS|MASTERCARD|INTERAC|AMEX|DEBIT|CREDIT|CARD|CASH|CHANGE|TENDER|PAYMENT|PAID|AMOUNT)(?: CARD| PAID| TEND| TENDERED| RECEIVED| DUE)?"#
    private static let settlementPattern = "^(" + tenderLabel + #")\s*:?\s*(?:(?:CAD|USD|HKD|EUR|GBP|CNY|JPY)\s*|(?:CA|US|HK)(?=\$))?\$?\s*(\d{1,7}[.,]\d{2})$"#

    static func settlement(_ row: Row, upper: String) -> ParsedReceipt.Settlement? {
        guard !upper.hasPrefix("AMOUNT DUE"),
              let m = matches(settlementPattern, upper).first,
              let label = Range(m.range(at: 1), in: upper), let number = Range(m.range(at: 2), in: upper),
              let amount = printedMoney(String(upper[number])) else { return nil }
        let role: ParsedReceipt.Settlement.Role
        switch upper[label].split(separator: " ").first {
        case "CASH": role = .cash
        case "CHANGE": role = .change
        case "TENDER", "PAYMENT", "PAID": role = .payment
        case "AMOUNT": role = .amount
        default: role = .card
        }
        return .init(role: role, amount: amount, sourceLineIDs: row.ids)
    }

    /// Work only on interpretation copies. Keep both the rate and the taxable
    /// base in the original observations, even when only the tax enters the ledger.
    static func fiscalRows(_ rows: [Row]) -> [Row] {
        var output = rows
        var tenderSeen = false
        for i in rows.indices {
            let row = rows[i], value = fieldText(row.text)
            if first(#"^(?:VISA|MASTERCARD|AMEX|INTERAC|CASH|CARD|DEBIT|CREDIT|CHANGE|TENDER|PAID|PAYMENT)\b"#, value) != nil {
                tenderSeen = true
            }
            if !tenderSeen && (value.hasPrefix("ORDER TOTAL") || value.hasPrefix("PURCHASE TOTAL") || value.hasPrefix("MONTANT TOTAL")) {
                let canonical = value.replacingOccurrences(of: #"^(?:ORDER|PURCHASE|MONTANT) TOTAL\b"#, with: "TOTAL", options: .regularExpression)
                if summaryAmountSyntaxIsClear(canonical) { output[i].text = canonical }
            } else if value.hasPrefix("PRICE SUBTOTAL") || value.hasPrefix("SUB-TOTAL") {
                let canonical = value.replacingOccurrences(of: #"^(?:PRICE SUBTOTAL|SUB-TOTAL)\b"#, with: "SUBTOTAL", options: .regularExpression)
                if summaryAmountSyntaxIsClear(canonical) || canonical == "SUBTOTAL" { output[i].text = canonical }
            } else if value.hasPrefix("TOTAL TAX") || value.hasPrefix("SALES TAX TOTAL") {
                let canonical = value.replacingOccurrences(of: #"^(TOTAL TAX|SALES TAX TOTAL)\b"#, with: "TAX", options: .regularExpression)
                if first(#"^TAX\s*:?\s*(?:\$?\s*\d{1,7}[.,]\d{2})?$"#, canonical) != nil {
                    output[i].text = canonical
                }
            } else if value.contains("ST") {
                if first(#"^HST\s*\(TOTAL GST[+/& ]PST\)"#, value) != nil {
                    output[i].text = value.replacingOccurrences(of: #"^HST\s*\(TOTAL GST[+/& ]PST\)"#, with: "HST", options: .regularExpression)
                }
                if row.parts.count == 3,
                   first(#"^(?:[A-Z]\s*=\s*)?(?:HST|GST|PST|QST)\s+\d{1,2}(?:[.,]\d+)?%?$"#, fieldText(row.parts[0].text)) != nil,
                   first(#"^\$?\d+[.,]\d{2}\s*@\s*\d{1,2}(?:[.,]\d+)?%?$"#, row.parts[1].text) != nil,
                   first(#"^\$?\d+[.,]\d{2}$"#, row.parts[2].text) != nil,
                   let base = first(#"^\$?\d+[.,]\d{2}"#, row.parts[1].text).flatMap(printedMoney), let amount = printedMoney(row.parts[2].text),
                   let a = printedTaxRate(row.parts[0].text.replacingOccurrences(of: "%", with: "") + "%"),
                   let b = printedTaxRate(row.parts[1].text.replacingOccurrences(of: "%", with: "") + "%"),
                   Decimal(a.coefficient) * pow(Decimal(10), Int(b.scale)) == Decimal(b.coefficient) * pow(Decimal(10), Int(a.scale)),
                   extensionMatches(a, rate: base, amount: amount) {
                    output[i].text = row.parts[0].text + " " + row.parts[2].text
                }
            }
        }
        // Look for a sequence of two columns displaced by the same tilt.
        // The first or last label must establish the direction unambiguously.
        var removed = Set<Int>()
        func price(_ i: Int, _ step: Int) -> ReceiptOCRBox? {
            let j = i + step
            guard output.indices.contains(j), output[i].height > 0,
                  output[j].parts.count == 1, let box = output[j].parts[0].boundingBox,
                  box.x > 0.5, output[i].parts.allSatisfy({ ($0.boundingBox.map { $0.x + $0.width } ?? 1) < box.x }),
                  abs(output[i].center - output[j].center) <= min(output[i].height, output[j].height) * 1.05,
                  first(#"^\$?\s*\d{1,7}[.,]\d{2}$"#, output[j].text) != nil else { return nil }
            return box
        }
        for i in output.indices where output[i].height > 0 && output[i].text.uppercased().hasPrefix("SUB") {
            guard first(#"^SUB\s*TOTAL\s*:?$"#, fieldText(output[i].text)) != nil,
                  output.indices.contains(i+2),
                  first(#"^(?:HST|GST|PST|QST|TAX)\s*:?$"#, fieldText(output[i+2].text)) != nil else { continue }
            let end = [i+4, i+6].first { k in
                output.indices.contains(k) && fieldText(output[k].text) == "TOTAL"
                    && (k == i+4 || first(#"^\p{L}{2,12}$"#, output[i+4].text) != nil)
            }
            let directions = [-1,1].filter { step in
                guard let a = price(i, step), let b = price(i+2, step),
                      abs(a.x + a.width - b.x - b.width) < 0.05 else { return false }
                if let end, let c = price(end, step) {
                    let anchored = step == 1 ? price(i, -1) == nil : price(end, 1) == nil
                    return anchored && abs(a.x + a.width - c.x - c.width) < 0.05
                }
                return step == 1 && price(i,-1) == nil
            }
            guard directions.count == 1, let step = directions.first else { continue }
            var indices = [i,i+2]
            if let end, price(end, step) != nil { indices.append(end) }
            for k in indices {
                let j = k + step
                let amount = output[j]
                output[k].text += " " + amount.text
                output[k].parts += amount.parts
                output[k].ids += amount.ids
                removed.insert(j)
            }
        }
        return output.indices.compactMap { removed.contains($0) ? nil : output[$0] }
    }
}
