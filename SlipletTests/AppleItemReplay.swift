#if DEBUG && targetEnvironment(simulator)
import Foundation
@testable import Sliplet

/// Candidate-only experiment. The model can select printed evidence, never supply a price.
struct AppleItemReplay {
    struct Option {
        let line: ParsedReceipt.Line
        let replacing: UUID?
    }
    let options: [Option]

    init(_ parsed: ParsedReceipt, lines: [ReceiptOCRLine]) {
        let rows = ReceiptParser.rows(lines)
        let used = Set(parsed.lines.flatMap(\.sourceLineIDs))
        func sources(_ code: String) -> Set<UUID> {
            Set(parsed.issues.filter { $0.code == code }.flatMap(\.sourceLineIDs))
        }
        let names = sources("unpriced_source_row"), prices = sources("unpaired_amount")
        var candidates = [Option]()
        for (i, name) in rows.enumerated() {
            let text = ReceiptParser.fieldText(name.text)
            guard names.isSuperset(of: name.ids), used.isDisjoint(with: name.ids),
                  name.text.count <= 80, ReceiptParser.monetaryTokens(text).isEmpty,
                  ReceiptParser.first(ReceiptParser.metadataPattern, text) == nil,
                  ReceiptParser.first(#"\b(TAX|HST|GST|PST|QST|TIP|FEE|DISCOUNT|REFUND|TOTAL|COUPON|DEPOSIT|RETURN)\b"#, text) == nil,
                  ReceiptParser.summaryLabel(text) == nil else { continue }
            for j in [i-1, i+1] where rows.indices.contains(j) {
                let other = rows[j]
                guard abs(name.center - other.center) <= 2.2 * max(name.height, other.height) else { continue }
                if prices.isSuperset(of: other.ids), used.isDisjoint(with: other.ids),
                   ReceiptParser.first(#"^\$?\d{1,7}[.,]\d{2}$"#, other.text) != nil,
                   let amount = ReceiptParser.firstPrintedMoney(other.text), amount > 0 {
                    let line = ParsedReceipt.Line(kind: "purchase", description: name.text, amount: amount,
                        quantity: nil, sourceLineIDs: name.ids + other.ids)
                    candidates.append(Option(line: line, replacing: nil))
                } else if var item = parsed.lines.first(where: {
                    $0.kind == "purchase" && $0.sourceLineIDs == other.ids && $0.quantity == nil && $0.amount > 0
                }) {
                    item.description = i < j ? name.text + " " + item.description : item.description + " " + name.text
                    item.sourceLineIDs = rows[min(i,j)].ids + rows[max(i,j)].ids
                    candidates.append(Option(line: item, replacing: item.id))
                }
            }
            if candidates.count >= 12 { break }
        }
        options = Array(candidates.prefix(12))
    }

    var choices: AppleReceiptReader.Choices {
        let products = options.enumerated().map {
            "\($0.offset + 1). \($0.element.line.description) | \(ExactInput.format($0.element.line.amount))"
        }
        return .init(prompt: """
            No merchant candidates. Return merchant 0. Each pair may combine adjacent rows.
            Only select if the entire name belongs to ONE product at that price.
            Reject headers, separate products, SKU-only lines and unrelated continuations.
            Item-price pairs
            """ + "\n" + products.joined(separator: "\n"), headingOnly: false)
    }

    func applying(_ numbers: [Int], to parsed: ParsedReceipt) -> ParsedReceipt {
        var result = parsed
        let selected = numbers.compactMap { $0 > 0 && $0 <= options.count ? options[$0-1] : nil }
        let counts = Dictionary(grouping: selected.flatMap { $0.line.sourceLineIDs }, by: { $0 })
        for choice in selected where choice.line.sourceLineIDs.allSatisfy({ counts[$0]?.count == 1 }) {
            if let id = choice.replacing {
                guard let index = result.lines.firstIndex(where: { $0.id == id }) else { continue }
                result.lines[index] = choice.line
            } else {
                result.lines.append(choice.line)
            }
        }
        return result
    }
}
#endif
