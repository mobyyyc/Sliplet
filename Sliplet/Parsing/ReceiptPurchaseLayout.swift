import Foundation

extension ReceiptParser {
    /// Some sideways photos yield upright strings but vertical boxes. Rotate only
    /// parser coordinates, and only when a repeated price column establishes direction.
    static func purchaseCoordinates(_ input: [ReceiptOCRLine]) -> [ReceiptOCRLine] {
        guard input.count >= 8, input.allSatisfy({ $0.boundingBox != nil }),
              input.filter({ guard let b = $0.boundingBox else { return false }
                  return b.height > 1.5 * b.width }).count * 5 >= input.count * 4 else { return input }
        let prices = input.filter { first(#"^\s*(?:[A-Z]\s+)?\$?\d+[.,]\d\d-?(?:\s*[A-Z])?\s*$"#, $0.text) != nil }
            .compactMap(\.boundingBox)
        guard prices.count >= 3 else { return input }
        let column = prices.map { $0.y + $0.height / 2 }.sorted()[prices.count / 2]
        let aligned = prices.filter { abs($0.y + $0.height / 2 - column) < 0.045 }
        guard aligned.count >= 3, aligned.count * 3 >= prices.count * 2 else { return input }
        let labels = input.filter { $0.text.filter(\.isLetter).count >= 3 }.compactMap(\.boundingBox)
        var left = 0, right = 0
        for p in aligned {
            let peers = labels.filter { abs($0.x + $0.width / 2 - p.x - p.width / 2) <= min($0.width, p.width) * 0.7 }
            if peers.contains(where: { $0.y + $0.height < p.y }) { left += 1 }
            if peers.contains(where: { $0.y > p.y + p.height }) { right += 1 }
        }
        guard max(left, right) >= 3, max(left, right) > 2 * min(left, right) else { return input }
        let clockwise = left > right
        return (try? input.map { line -> ReceiptOCRLine in
            guard let b = line.boundingBox else { throw ReceiptValidationError.invalidEvidence }
            let x = clockwise ? b.y : max(0, 1 - (b.y + b.height))
            let y = clockwise ? max(0, 1 - (b.x + b.width)) : b.x
            let box = try ReceiptOCRBox(x: x, y: y, width: min(1 - x, b.height), height: min(1 - y, b.width))
            return ReceiptOCRLine(id: line.id, text: line.text, engineConfidence: line.engineConfidence, boundingBox: box)
        }) ?? input
    }

    /// Recover a printed extension immediately below an otherwise unassigned name.
    /// Both monetary tokens must be present. The arithmetic only vetoes bad links.
    static func recoverPurchaseLinks(_ parsed: inout ParsedReceipt, rows: [Row]) {
        guard rows.count >= 2, rows.allSatisfy({ $0.height > 0 }),
              rows.contains(where: { $0.text.contains("@") || $0.text.contains("×") || $0.text.contains(" X ") }) else { return }
        var occupied = Set(parsed.lines.flatMap(\.sourceLineIDs))
        var recovered = [ParsedReceipt.Line]()
        var consumed = Set<UUID>()
        let weight = #"^(\d+(?:[.,]\d+)?)\s*(KG|LBS?)\s*@\s*(\$?\d+[.,]\d{2})\s*/\s*(KG|LBS?)\s+(?:([A-Z])\s+)?(\$?\d+[.,]\d{2})$"#
        let count = #"^(?:(\d{5,14})\s+)?(\d{1,4})\s*[@×X]\s*(?:(\d{1,4})\s*/\s*)?(\$?\d+[.,]\d{2})\s+(?:([A-Z])\s+)?(\$?\d+[.,]\d{2})$"#
        for i in 1..<rows.count {
            let head = rows[i - 1], tail = rows[i]
            let name = head.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if summaryLabel(name) != nil || first(#"^(?:CASH|VISA|MASTERCARD|DEBIT|CREDIT|TENDER|CHANGE)\b"#, fieldText(name)) != nil { break }
            guard tail.text.contains("@") || tail.text.contains("×") || tail.text.contains(" X "),
                  occupied.isDisjoint(with: head.ids), occupied.isDisjoint(with: tail.ids),
                  head.parts.count == 1, name.filter(\.isLetter).count >= 2,
                  first(metadataPattern, fieldText(name)) == nil,
                  first(#"^(?:TAX|HST|GST|PST|QST|TPS|TVQ|COUPON|DISCOUNT|REBATE|DEPOSIT|TIP|AMOUNT|FEE|REFUND|RETURN|ADJUSTMENT)\b"#, fieldText(name)) == nil,
                  first(quantityPattern, name) == nil, matches(moneyPattern, name).isEmpty,
                  merchant(name) == nil, dateCandidates(name).isEmpty,
                  let label = head.parts.first?.boundingBox, let rateBox = tail.parts.first?.boundingBox,
                  let end = tail.parts.last?.boundingBox,
                  (0.45...1.65).contains((head.center - tail.center) / min(head.height, tail.height)),
                  rateBox.x >= label.x, rateBox.x - label.x <= head.height * 4,
                  end.x + end.width > label.x + label.width,
                  tail.parts.count >= 2, end.x > rateBox.x + rateBox.width * 0.8,
                  let last = tail.parts.last, monetaryTokens(last.text).count == 1 else { continue }
            let text = tail.text.uppercased().trimmingCharacters(in: .whitespaces)
            let weighted = matches(weight, text).first
            guard let match = weighted ?? matches(count, text).first else { continue }
            func part(_ n: Int) -> String? { Range(match.range(at: n), in: text).map { String(text[$0]) } }
            guard let qtyText = part(weighted == nil ? 2 : 1), let qty = printedQuantity(qtyText), qty.coefficient > 0,
                  let rate = part(weighted == nil ? 4 : 3).flatMap(printedMoney),
                  let amount = part(6).flatMap(printedMoney), rate > 0, amount > 0 else { continue }
            let sku = weighted == nil ? part(1) : nil
            let bundle = weighted == nil ? part(3).flatMap(Int64.init) ?? 1 : 1
            guard bundle > 0, sku == nil || printedSKU(name) == nil,
                  weighted == nil || part(2)?.prefix(2) == part(4)?.prefix(2),
                  bundle == 1 ? extensionMatches(qty, rate: rate, amount: amount)
                              : qty.coefficient * rate == bundle * amount else { continue }
            if let repeated = first(#"^\(\d+\)"#, name), String(repeated.dropFirst().dropLast()) != qtyText { continue }
            let ids = head.ids + tail.ids
            var line = ParsedReceipt.Line(kind: "purchase", description: name, amount: amount, quantity: qty, sourceLineIDs: ids)
            line.unit = weighted == nil ? nil : part(2)
            line.unitPrice = bundle == 1 ? rate : nil
            line.sku = sku ?? printedSKU(name)
            line.taxMarker = part(5)
            recovered.append(line)
            occupied.formUnion(ids)
            consumed.formUnion(ids)
        }
        guard !recovered.isEmpty else { return }
        let order = Dictionary(rows.enumerated().flatMap { i, row in row.ids.map { ($0, i) } }, uniquingKeysWith: min)
        func index(_ line: ParsedReceipt.Line) -> Int { line.sourceLineIDs.compactMap { order[$0] }.min() ?? Int.max }
        parsed.lines.append(contentsOf: recovered)
        parsed.lines.sort { index($0) < index($1) }
        parsed.issues.removeAll { ["unpriced_source_row", "quantity_association_uncertain", "unpaired_amount"].contains($0.code)
            && !$0.sourceLineIDs.isEmpty && consumed.isSuperset(of: $0.sourceLineIDs) }
    }

    /// A barcode and amount on a separate row establish a two-line purchase.
    /// For a run, require an unambiguous end before applying a shared direction.
    static func barcodeRows(_ rows: [Row]) -> [Row] {
        guard rows.count >= 2, rows.allSatisfy({ $0.height > 0 }),
              rows.contains(where: { $0.parts.count == 2 && (12...14).contains($0.parts[0].text.count) }) else { return rows }
        var positions = [Int]()
        for (i, row) in rows.enumerated() {
            if summaryLabel(row.text) != nil || first(metadataPattern, fieldText(row.text)) != nil && !monetaryTokens(row.text).isEmpty { break }
            guard row.parts.count == 2, row.parts[0].text.first?.isNumber == true,
                  first(#"^\d{12,14}$"#, row.parts[0].text) != nil,
                  first(#"^\$?\d+[.,]\d{2}(?:\s*[AEHN])?$"#, row.parts[1].text) != nil,
                  let a = row.parts[0].boundingBox, let b = row.parts[1].boundingBox,
                  b.x > a.x + a.width, b.x > 0.5 else { continue }
            positions.append(i)
        }
        guard !positions.isEmpty else { return rows }
        func name(_ index: Int, _ step: Int) -> Bool {
            guard rows.indices.contains(index + step) else { return false }
            let a = rows[index], b = rows[index + step]
            guard b.parts.count == 1, let code = a.parts.first?.boundingBox, let label = b.parts.first?.boundingBox,
                  abs(label.x - code.x) < 0.025, abs(b.center - a.center) < 1.6 * min(b.height, a.height),
                  b.text.filter(\.isLetter).count >= 3, first(#"^\p{L}"#, b.text) != nil,
                  first(#"^(?:TAX|HST|GST|PST|QST|TIP|FEE|RETURN|REFUND|DISCOUNT|COUPON|DEPOSIT|ADJUSTMENT|AMOUNT|REBATE)\b"#, fieldText(b.text)) == nil,
                  first(metadataPattern, fieldText(b.text)) == nil, summaryLabel(b.text) == nil,
                  first(quantityPattern, b.text) == nil, matches(moneyPattern, b.text).isEmpty,
                  merchant(b.text) == nil, dateCandidates(b.text).isEmpty else { return false }
            return true
        }
        var replacements = [Int: Row](), consumed = Set<Int>()
        var cursor = 0
        while cursor < positions.count {
            let start = cursor
            cursor += 1
            while cursor < positions.count, positions[cursor] == positions[cursor - 1] + 2,
                  name(positions[cursor], -1), name(positions[cursor - 1], 1) { cursor += 1 }
            let run = positions[start..<cursor]
            let directions = [-1, 1].filter { step in run.allSatisfy { name($0, step) } }
            guard directions.count == 1, let step = directions.first else { continue }
            for i in run {
                var row = rows[i]
                let label = rows[i + step]
                let ordered = [row.parts[0], label.parts[0], row.parts[1]]
                row.text = ordered.map(\.text).joined(separator: " ")
                row.parts = ordered
                row.ids = ordered.map(\.id)
                consumed.insert(i + step)
                replacements[i] = row
            }
        }
        return rows.indices.compactMap { consumed.contains($0) ? nil : replacements[$0] ?? rows[$0] }
    }

    /// A signed coupon must explicitly reference the immediately preceding SKU.
    /// A bare negative amount or adjacency alone never identifies an owner.
    static func adjacentCoupon(_ row: Row, previous: Row?, purchase: ParsedReceipt.Line?,
                               amount: Int64, prefix: String) -> UUID? {
        guard amount < 0, let previous, let purchase, purchase.kind == "purchase",
              purchase.amount >= -amount, purchase.sourceLineIDs == previous.ids,
              let sku = purchase.sku, sku.count >= 5,
              let code = ReceiptDiscountReferences.costcoItemCode(in: prefix),
              !code.drop(while: { $0 == "0" }).isEmpty,
              code.drop(while: { $0 == "0" }) == sku.drop(while: { $0 == "0" }),
              (0.45...1.6).contains((previous.center - row.center) / max(0.000001, min(row.height, previous.height))),
              previous.parts.count >= 2, row.parts.count >= 2,
              let p = previous.parts.last?.boundingBox, let d = row.parts.last?.boundingBox,
              abs(p.x + p.width - d.x - d.width) < 0.035 else { return nil }
        return purchase.id
    }
}
