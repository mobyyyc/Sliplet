import Foundation

/// T03's geometric row grouping and deterministic parser, ported to Swift.
/// OCR observations and parser output are retained separately. No inferred tax arithmetic.
struct ParsedReceipt: Codable, Sendable {
    struct Line: Codable, Equatable, Sendable {
        var kind: String
        var description: String
        var amount: Int64
        var quantity: ReceiptDecimal?
        var sourceLineIDs: [UUID]
        var id = UUID()
        // Optional for decoding historical parser evidence unchanged.
        var sku: String? = nil
        var unitPrice: Int64? = nil
        var taxMarker: String? = nil
        var rate: ReceiptDecimal? = nil
        var unit: String? = nil
        var discountScope: ReceiptDiscountScope? = nil

        /// Keep the full printed description in evidence. Omit a verified rate
        /// suffix from the editable name only when its fields are also present.
        var reviewName: String {
            guard kind == "purchase", let quantity, let unitPrice,
                  ReceiptParser.extensionMatches(quantity, rate: unitPrice, amount: amount),
                  let split = ReceiptParser.rateSuffix(description),
                  split.quantity == quantity, split.price == unitPrice else { return description }
            return split.name
        }
    }
    var merchant: String?
    var date: ReceiptDate?
    var currency: ReceiptCurrency?
    var subtotal: Int64?
    var total: Int64?
    var settlements: [Settlement]?
    var suggestedCurrency: ReceiptCurrency?
    var lines: [Line] = []
    var issues: [ReceiptExtractionIssue] = []

    func fields() -> ReceiptFields {
        func money(_ value: Int64?) -> ReceiptMoney? {
            guard let currency, let value else { return nil }
            return ReceiptMoney(minorUnits: value, currency: currency)
        }
        return ReceiptFields(merchant: merchant, purchaseDate: date, currency: currency,
            items: lines.filter { $0.kind == "purchase" }.map {
                ReceiptLine(id: $0.id, description: $0.description, sku: $0.sku, quantity: $0.quantity,
                            unitPrice: money($0.unitPrice), amount: money($0.amount), taxMarker: $0.taxMarker,
                            sourceLineIDs: $0.sourceLineIDs, unit: $0.unit)
            }, adjustments: lines.filter { $0.kind != "purchase" }.map {
                ReceiptAdjustment(id: $0.id, kind: ReceiptAdjustment.Kind(rawValue: $0.kind) ?? .other,
                                  label: $0.description, amount: money($0.amount), rate: $0.rate, sourceLineIDs: $0.sourceLineIDs,
                                  discountScope: $0.discountScope)
            }, subtotal: money(subtotal), total: money(total))
    }
}

enum ExactInput {
    static let maximumMinorUnits: Int64 = 100_000_000_000
    static func money(_ input: String, scale: UInt8 = 2) -> Int64? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 24 else { return nil }
        let negative = text.hasPrefix("-") || text.hasSuffix("-")
        guard !(text.hasPrefix("-") && text.hasSuffix("-")) else { return nil }
        if text.hasPrefix("-") { text.removeFirst() }
        if text.hasSuffix("-") { text.removeLast() }
        if text.hasPrefix("$") { text.removeFirst() }
        if text.contains(",") {
            guard ReceiptParser.first(#"^\d{1,3}(?:,\d{3})+(?:\.\d{1,6})?$"#, text) == text else { return nil }
            text = text.replacingOccurrences(of: ",", with: "")
        }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, !parts[0].isEmpty,
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              parts.count == 1 || (!parts[1].isEmpty && parts[1].count <= Int(scale)),
              let whole = Int64(parts[0]), scale <= 6 else { return nil }
        let multiplier = (0..<scale).reduce(Int64(1)) { value, _ in value * 10 }
        let (base, overflow) = whole.multipliedReportingOverflow(by: multiplier)
        guard !overflow else { return nil }
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        let tail = Int64(fraction + String(repeating: "0", count: Int(scale) - fraction.count)) ?? 0
        let (sum, addedOverflow) = base.addingReportingOverflow(tail)
        guard !addedOverflow, sum <= maximumMinorUnits else { return nil }
        return negative ? -sum : sum
    }
    static func decimal(_ input: String) -> ReceiptDecimal? {
        let parts = input.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 2, !parts[0].isEmpty,
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }),
              (parts.count == 1 || parts[1].count <= 9), let coefficient = Int64(parts.joined()), coefficient > 0 else { return nil }
        return try? ReceiptDecimal(coefficient: coefficient, scale: UInt8(parts.count == 2 ? parts[1].count : 0))
    }
    static func format(_ value: Int64, scale: UInt8 = 2) -> String {
        let digits = String(value.magnitude)
        guard scale > 0 else { return (value < 0 ? "-" : "") + digits }
        let padded = String(repeating: "0", count: max(0, Int(scale) + 1 - digits.count)) + digits
        let index = padded.index(padded.endIndex, offsetBy: -Int(scale))
        return (value < 0 ? "-" : "") + padded[..<index] + "." + padded[index...]
    }
    static func quantity(_ value: ReceiptDecimal?) -> String {
        value.map { format($0.coefficient, scale: $0.scale) } ?? ""
    }
    static func date(_ text: String) -> ReceiptDate? {
        let p = text.split(separator: "-")
        guard p.count == 3, p[0].count == 4, let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]) else { return nil }
        return try? ReceiptDate(year: y, month: m, day: d)
    }
    static func dateText(_ value: ReceiptDate?) -> String {
        value.map { String(format: "%04d-%02d-%02d", $0.year, $0.month, $0.day) } ?? ""
    }
    static let currencies: [String: UInt8] = ["CAD": 2, "USD": 2, "EUR": 2, "GBP": 2, "CNY": 2, "HKD": 2, "JPY": 0]
    static func currency(_ code: String) -> ReceiptCurrency? {
        guard let scale = currencies[code] else { return nil }
        return try? ReceiptCurrency(code: code, minorUnitScale: scale)
    }
}

enum ReceiptParser {
    static let version = "p35-33-fiscal-roles-0.13.0"
    struct Row { var text: String; var ids: [UUID]; var center: Double; var height: Double; var parts: [ReceiptOCRLine] }
    static func matches(_ pattern: String, _ text: String) -> [NSTextCheckingResult] {
        (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]))?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
    }
    static func first(_ pattern: String, _ text: String) -> String? {
        guard let match = matches(pattern, text).first, let range = Range(match.range, in: text) else { return nil }
        return String(text[range])
    }
    static func rows(_ input: [ReceiptOCRLine], purchaseLayout: Bool = true) -> [Row] {
        let lines = purchaseLayout ? purchaseCoordinates(input) : input
        // Without complete geometry, input order is the only trustworthy ordering.
        if lines.contains(where: { $0.boundingBox == nil }) {
            return lines.enumerated().map { index, line in
                Row(text: line.text, ids: [line.id], center: -Double(index), height: 0, parts: [line])
            }
        }
        var groups: [Row] = []
        for line in lines.sorted(by: {
            let a = $0.boundingBox, b = $1.boundingBox
            if a == nil || b == nil { return false }
            let ay = a!.y + a!.height / 2, by = b!.y + b!.height / 2
            return ay == by ? a!.x < b!.x : ay > by
        }) {
            guard let box = line.boundingBox else {
                groups.append(Row(text: line.text, ids: [line.id], center: -Double(groups.count), height: 0, parts: [line])); continue
            }
            let center = box.y + box.height / 2
            if let index = groups.firstIndex(where: { abs($0.center - center) <= min($0.height, box.height) * 0.45 }) {
                groups[index].parts.append(line)
            } else { groups.append(Row(text: "", ids: [], center: center, height: box.height, parts: [line])) }
        }
        return groups.sorted { $0.center > $1.center }.map { group in
            var group = group
            let parts = group.parts.sorted { ($0.boundingBox?.x ?? 0) < ($1.boundingBox?.x ?? 0) }
            group.parts = parts
            group.text = parts.map(\.text).joined(separator: " ")
            group.ids = parts.map(\.id)
            return group
        }
    }
    static let moneyPattern = #"(?<![\d.,])(-?\$?(?:(?:\d{1,3}(?:,\d{3})+|\d{1,7})\.\d{2}|\d{1,7},\d{2})-?)(?![\d.,])"#
    /// Decimal comma is accepted only with exactly two fractional digits and no dot.
    /// This never inserts a missing separator, sign or currency.
    static func printedMoney(_ token: String) -> Int64? {
        if !token.contains("."), token.filter({ $0 == "," }).count == 1,
           first(#"^-?\$?\d{1,7},\d{2}-?$"#, token) == token {
            return ExactInput.money(token.replacingOccurrences(of: ",", with: "."))
        }
        return ExactInput.money(token)
    }
    static func monetaryTokens(_ text: String) -> [NSTextCheckingResult] {
        matches(moneyPattern, text).filter { token in
            guard let range = Range(token.range, in: text) else { return false }
            let tail = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
            return !tail.hasPrefix("%") && first(#"^(?:KG\b|LBS?\b|X(?=\b|\d)|×|@)"#, tail) == nil
        }
    }
    static func firstPrintedMoney(_ text: String) -> Int64? {
        guard let token = monetaryTokens(text).first, let range = Range(token.range, in: text) else { return nil }
        return printedMoney(String(text[range]))
    }
    static func printedSKU(_ description: String) -> String? {
        // Keep the full printed description. Only explicit SKU labels or long leading
        // product codes are metadata; short leading numbers may instead be quantities.
        if let marked = first(#"^SKU\s*[:#]?\s*\d{1,14}\b"#, description) {
            return first(#"\d{1,14}"#, marked)
        }
        guard let prefix = first(#"^(?:[AEHN]\s+)?\d{5,14}\s+(?=\p{L})"#, description) else { return nil }
        return first(#"\d{5,14}"#, prefix)
    }
    static func printedUnit(_ text: String) -> String? {
        guard let quantity = first(quantityPattern, text) else { return nil }
        return first(#"(?:KG|LBS?)\b"#, quantity)?.uppercased()
    }
    static func printedTaxRate(_ text: String) -> ReceiptDecimal? {
        let tokens = matches(#"(?<![\d.,])\d{1,3}(?:[.,]\d{1,6})?\s*%"#, text)
        guard tokens.count == 1, let range = Range(tokens[0].range, in: text) else { return nil }
        let numeric = text[range].replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        let pieces = numeric.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count <= 2, let coefficient = Int64(pieces.joined()), coefficient >= 0 else { return nil }
        let scale = pieces.count == 2 ? pieces[1].count : 0
        guard scale <= 6 else { return nil }
        return try? ReceiptDecimal(coefficient: coefficient, scale: UInt8(scale + 2))
    }
    // A pack size such as 2×500 mL belongs to the name, not the purchased count.
    static let quantityPattern = #"\b(?<![.,])\d+(?:[.,]\d+)?\s*(?:KG\b|LBS?\b|(?:X(?=\b|\d)|×)(?!\s*\d+(?:[.,]\d+)?\s*(?:ML|L|G|OZ|CT|PCS)\b)|@)"#

    static func printedQuantity(_ literal: String) -> ReceiptDecimal? {
        guard let number = first(#"^\d+(?:[.,]\d+)?"#, literal) else { return nil }
        return ExactInput.decimal(number.replacingOccurrences(of: ",", with: "."))
    }

    static func rateSuffix(_ text: String) -> (name: String, quantity: ReceiptDecimal, price: Int64)? {
        guard let match = matches(#"\s+(\d+(?:[.,]\d+)?\s*(?:(?:KG|LBS?)\s*@|[X×@]))\s*(\$?\d+[.,]\d{2})(?:\s*/\s*(?:KG|LBS?))?$"#, text).first,
              let suffix = Range(match.range, in: text),
              let q = Range(match.range(at: 1), in: text), let r = Range(match.range(at: 2), in: text),
              let quantity = printedQuantity(String(text[q])), let price = printedMoney(String(text[r])) else { return nil }
        let name = String(text[..<suffix.lowerBound]).trimmingCharacters(in: .whitespaces)
        guard first(#"\p{L}"#, name) != nil else { return nil }
        return (name, quantity, price)
    }

    private static func unitsAgree(_ text: String) -> Bool {
        guard let denominator = first(#"/\s*(?:KG|LBS?)\b"#, text) else { return true }
        guard let unit = printedUnit(text) else { return false }
        return denominator.uppercased().hasSuffix(unit) || (unit.hasPrefix("LB") && denominator.uppercased().contains("LB"))
    }

    private static let discountLabel = #"^(?:(?:ORDER|BASKET|SUBTOTAL)\s+)?(?:DISCOUNT|COUPON|REBATE|RABAIS|REMISE)\b"#

    /// Vision can return a printed minus as its own observation. Join only
    /// explicit discount labels with one amount and one unambiguous sign.
    private static func discountText(_ text: String) -> String {
        guard text.contains("-") || text.contains("−"),
              first(discountLabel, fieldText(text)) != nil, monetaryTokens(text).count == 1 else { return text }
        return text.replacingOccurrences(of: #"(?<=\s)[−-]\s*(?=\$?\d+[.,]\d{2}$)"#, with: "-", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=\d)\s*[−-]$"#, with: "-", options: .regularExpression)
    }

    static let metadataPattern = #"^(?:CASH|VISA|MASTERCARD|DEBIT|CREDIT|CHANGE|TENDER|BALANCE|SAVINGS|YOU SAVED|MEMBER|REGISTER|AUTH|TRANSACTION|STORE|TERMINAL|TEL|PHONE|DATE|TIME|ITEMS SOLD|TOTAL ITEMS|TOTAL NUMBER OF ITEMS|TOTAL SAVINGS|TOTAL DISCOUNT)\b"#

    /// Strip decoration for field classification only; purchase descriptions/SKUs stay intact.
    static func fieldText(_ text: String) -> String {
        text.replacingOccurrences(of: #"^[\s*:=]+"#, with: "", options: .regularExpression).uppercased()
    }
    enum SummaryKind { case subtotal, total }

    /// Match a complete field label, not a product that happens to begin with TOTAL.
    /// Only label decoration is normalized; financial characters are never repaired.
    static func summaryLabel(_ text: String) -> (kind: SummaryKind, remainder: String)? {
        let value = text.replacingOccurrences(of: #"^[\s*:=#•·_]+"#, with: "", options: .regularExpression).uppercased()
        let labels: [(SummaryKind, String)] = [
            (.subtotal, #"^(?:SUB\s*TOTAL|SOUS[- ]?TOTAL)\b"#),
            (.total, #"^(?:(?:GRAND|SALE|TRANSACTION)\s+TOTAL|T\s*[O0]\s*T\s*A\s*L(?:\s+(?:AMOUNT(?:\s+DUE)?|DUE|[ÀA]\s+PAYER|TTC))?|AMOUNT\s+(?:DUE|PAYABLE))\b"#)
        ]
        for (kind, pattern) in labels {
            guard let prefix = first(pattern, value) else { continue }
            let rest = String(value.dropFirst(prefix.count))
            // A label may contain a currency, numeric evidence or separators, but
            // additional words establish a different role (e.g. TOTAL CEREAL).
            // Words before the amount distinguish a product. Stray text after an
            // amount leaves a summary unresolved; it must not turn into a purchase.
            let amountRange = monetaryTokens(rest).first.flatMap { Range($0.range, in: rest) }
            // Keep the dollar sign with region prefixes even when it starts the money token.
            let beforeAmount = amountRange.map { range in
                String(rest[..<range.lowerBound]) + (rest[range].hasPrefix("$") ? "$" : "")
            } ?? rest
            let withoutCurrency = beforeAmount.replacingOccurrences(
                of: #"\b(?:CAD|USD|HKD|EUR|GBP|CNY|JPY)\b|\b(?:CA|US|HK)(?=\$)"#, with: "", options: .regularExpression)
            guard first(#"\p{L}"#, withoutCurrency) == nil else { return nil }
            return (kind, rest)
        }
        return nil
    }

    static func summaryAmountSyntaxIsClear(_ text: String) -> Bool {
        guard let label = summaryLabel(text) else { return false }
        // A separately detected currency symbol may precede a single price.
        // Preserve every sign, digit and separator in the original amount.
        let tokens = monetaryTokens(label.remainder)
        guard tokens.count == 1, let range = Range(tokens[0].range, in: label.remainder) else { return false }
        // A dot separated from the digits can terminate the printed label.
        // The original regex range must already identify the complete amount.
        let prefix = String(label.remainder[..<range.lowerBound])
            .replacingOccurrences(of: #"^([\s:*=]*)\."#, with: "$1", options: .regularExpression)
        let amount = label.remainder[range]
        let currency = amount.hasPrefix("$") ? #"(?:CA|US|HK)$"# : #"(?:CA|US|HK)?\$\s+$"#
        let rest = (prefix.replacingOccurrences(of: currency, with: "", options: .regularExpression)
            + " " + String(label.remainder[range.upperBound...]))
            .replacingOccurrences(of: #"\b(?:CAD|USD|HKD|EUR|GBP|CNY|JPY)\b"#, with: "", options: .regularExpression)
        // Bars, parentheses, separated signs and stray digits are not decoration:
        // they could change an amount. Keep them unresolved rather than guessing.
        return first(#"^[\s:*=]*$"#, rest) != nil
    }

    static func merchant(_ text: String) -> String? {
        ReceiptMerchantDirectory.match(text)?.displayName
    }
    private static let months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]

    static func dateCandidates(_ text: String, noFrills: Bool = false) -> [(ReceiptDate, Bool)] {
        // Do not borrow a return deadline, expiry or promotional date.
        guard first(#"\b(?:RETURN BY|RETURN UNTIL|VALID UNTIL|EXPIRES?|EXPIRY|EXPIRATION|BEST BEFORE)\b"#, text) == nil else { return [] }
        let numeric = #"20\d{2}([./-])\d{1,2}\1\d{1,2}|\d{1,2}([/-])\d{1,2}\2(?:20)?\d{2}"#
        let named = #"\d{1,2}[ /-][A-Za-z]{3}[ /-]20\d{2}|[A-Za-z]{3}[ /-]\d{1,2},?[ /-]20\d{2}"#
        return matches(#"\b(?:"# + numeric + "|" + named + #")\b"#, text).flatMap { match -> [(ReceiptDate, Bool)] in
            guard let range = Range(match.range, in: text) else { return [] }
            let parts = text[range].uppercased().split { " ./,-".contains($0) }
            guard parts.count == 3, let last = Int(parts[2]) else { return [] }
            if let month = months.firstIndex(of: String(parts[0])) ?? months.firstIndex(of: String(parts[1])),
               let day = Int(parts[0]) ?? Int(parts[1]) {
                guard let date = try? ReceiptDate(year: last, month: month + 1, day: day) else { return [] }
                return [(date, false)]
            }
            guard let a = Int(parts[0]), let b = Int(parts[1]) else { return [] }
            if parts[0].count == 4 {
                guard let date = try? ReceiptDate(year: a, month: b, day: last) else { return [] }
                return [(date, false)]
            }
            let short = parts[2].count == 2
            let year = short ? 2000 + last : last
            var readings: [ReceiptDate] = []
            // Only this retailer's timestamp establishes the short year-first convention.
            if short, noFrills, text[range].contains("/"),
               let date = try? ReceiptDate(year: 2000 + a, month: b, day: last) {
                if first(#"\b\d{1,2}:\d{2}(?::\d{2})?\b|YY/MM/DD"#, text) != nil { return [(date, true)] }
                readings.append(date)
            }
            for (month, day) in [(a, b), (b, a)] {
                if let date = try? ReceiptDate(year: year, month: month, day: day), !readings.contains(date) {
                    readings.append(date)
                }
            }
            // Preserve the existing reviewable month-first draft for slash dates.
            // New dash forms and competing retailer timestamps require a choice.
            if text[range].contains("/"), !(short && noFrills), let ordinary = readings.first {
                return [(ordinary, true)]
            }
            return readings.map { ($0, true) }
        }
    }

    /// Some printers put the price on the first line and continue the item below it.
    /// Require the following SKU to re-establish the original product column.
    private static func pricedHeadContinuation(_ head: Row, _ tail: Row, next: Row) -> Row? {
        guard printedSKU(fieldText(head.text)) != nil,
              printedSKU(fieldText(next.text)) != nil,
              monetaryTokens(next.text).count == 1,
              matches(moneyPattern, head.text).count == 1,
              let price = monetaryTokens(head.text).first,
              let range = Range(price.range, in: head.text),
              first(#"^\s*[AEHN]?\s*$"#, String(head.text[range.upperBound...])) != nil,
              first(quantityPattern, head.text) == nil,
              let amount = firstPrintedMoney(head.text), amount >= 0,
              first(#"^\p{L}"#, tail.text) != nil,
              first(#"\d+[.,]\d+|[@%$]|^(?:TAX|HST|GST|PST|QST|TVQ|TPS|FEE|RETURN|REFUND|TIP|DEPOSIT|ADJUSTMENT|SAVINGS|TOTAL|SUBTOTAL|SKU)\b"#, tail.text) == nil,
              first(metadataPattern, tail.text) == nil, first(discountLabel, tail.text) == nil,
              first(quantityPattern, tail.text) == nil, summaryLabel(tail.text) == nil,
              merchant(tail.text) == nil, dateCandidates(tail.text).isEmpty,
              let left = head.parts.compactMap(\.boundingBox).map(\.x).min(),
              let indent = tail.parts.compactMap(\.boundingBox).map(\.x).min(),
              let nextLeft = next.parts.compactMap(\.boundingBox).map(\.x).min() else { return nil }
        let h = min(head.height, tail.height, next.height)
        guard h > 0, abs(left - nextLeft) <= 0.5 * h,
              (0.5...4).contains((indent - left) / h),
              (0.45...1.6).contains((head.center - tail.center) / h),
              (0.45...2.5).contains((tail.center - next.center) / h) else { return nil }
        var row = head
        row.text = String(head.text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces) + " " + tail.text + " " + String(head.text[range.lowerBound...])
        row.ids += tail.ids
        row.parts += tail.parts
        return row
    }

    /// Join only an explicit SKU description with its immediately following,
    /// indented priced continuation. Unanchored wrapping remains reviewable.
    static func purchaseContinuationRows(_ input: [Row]) -> [Row] {
        var result: [Row] = []
        var index = 0
        while index < input.count {
            let head = input[index]
            if index + 2 < input.count,
               let joined = pricedHeadContinuation(head, input[index + 1], next: input[index + 2]) {
                result.append(joined); index += 2; continue
            }
            guard index + 1 < input.count,
                  printedSKU(fieldText(head.text)) != nil,
                  matches(moneyPattern, head.text).isEmpty,
                  first(quantityPattern, head.text) == nil else {
                result.append(head); index += 1; continue
            }
            let tail = input[index + 1]
            let text = fieldText(tail.text)
            let distance = head.center - tail.center
            let height = min(head.height, tail.height)
            guard distance > height * 0.45, distance <= height * 1.75,
                  monetaryTokens(tail.text).count == 1,
                  first(#"^\p{L}"#, text) != nil,
                  printedSKU(text) == nil, summaryLabel(text) == nil,
                  first(metadataPattern, text) == nil,
                  first(#"^(?:HST|GST|PST|QST|TPS|TVQ|TAX|TAXES|DISCOUNT|COUPON|DEPOSIT|ADJUSTMENT)\b"#, text) == nil,
                  merchant(text) == nil, dateCandidates(text).isEmpty,
                  first(quantityPattern, text) == nil,
                  let left = head.parts.compactMap(\.boundingBox).map(\.x).min(),
                  let continuationLeft = tail.parts.compactMap(\.boundingBox).map(\.x).min(),
                  continuationLeft >= left + height * 0.5,
                  continuationLeft <= left + height * 4 else {
                result.append(head); index += 1; continue
            }
            var joined = head
            joined.text += " " + tail.text
            joined.ids += tail.ids
            joined.parts += tail.parts
            result.append(joined); index += 2
        }
        return result
    }

    /// Interpret an unpriced description and a separate single printed amount only when geometry
    /// gives a unique local pair. Existing priced rows and original grouping remain untouched.
    static func interpretationRows(_ input: [Row], knownRetailer: Bool, recoverTiltedTotal: Bool = true,
                                   unresolved: ((Row, Row) -> Void)? = nil) -> [Row] {
        guard input.allSatisfy({ $0.height > 0 }) else { return input }

        func isPrice(_ r: Row) -> Bool {
            guard matches(moneyPattern, r.text).count == 1, let token = first(moneyPattern, r.text) else { return false }
            let rest = r.text.replacingOccurrences(of: token, with: "").trimmingCharacters(in: .whitespaces)
            return rest.isEmpty || first(#"^[AEHN]$"#, rest) != nil
        }
        func isSummaryPrice(_ r: Row) -> Bool {
            guard monetaryTokens(r.text).count == 1, let token = first(moneyPattern, r.text) else { return false }
            let rest = r.text.replacingOccurrences(of: token, with: "").trimmingCharacters(in: .whitespaces)
            return rest.isEmpty || first(#"^(?:CAD|USD|HKD|EUR|GBP|CNY|JPY)\s*\$?$"#, rest.uppercased()) != nil
        }
        func isDescription(_ r: Row) -> Bool {
            let t = fieldText(r.text)
            if let label = summaryLabel(r.text) {
                return matches(moneyPattern, r.text).isEmpty && first(#"\d|[|()+-]"#, label.remainder) == nil
            }
            return matches(moneyPattern, r.text).isEmpty && first(#"\p{L}"#, t) != nil
                && first(quantityPattern, t) == nil && first(metadataPattern, t) == nil
                // Long explicit product-code prefixes are evidence; short numbers
                // and unlabelled quantity-like prefixes remain unresolved.
                && (first(#"^\d"#, t) == nil || printedSKU(t) != nil)
                && merchant(r.text) == nil && dateCandidates(r.text).isEmpty
                && first(#"\bCAD\b|CA\$|^\d+\s+(?:ST|AVE|ROAD|RD)\b"#, t) == nil
        }
        let prices = input.map(isPrice)
        let summaryPrices = input.map(isSummaryPrice)
        let candidates = input.indices.filter { prices[$0] || summaryPrices[$0] }
        guard !candidates.isEmpty else { return knownRetailer ? purchaseContinuationRows(input) : input }
        var descriptions = Set<Int>(), summaries = Set<Int>()
        for p in candidates {
            for d in [p - 1, p + 1] where input.indices.contains(d) && isDescription(input[d]) {
                descriptions.insert(d)
                if summaryLabel(input[d].text) != nil { summaries.insert(d) }
            }
        }
        func distance(_ d: Int, _ p: Int) -> Double? {
            let a = input[d], b = input[p]
            let summary = summaries.contains(d)
            guard descriptions.contains(d), summary ? summaryPrices[p] : prices[p] else { return nil }
            guard let right = a.parts.compactMap(\.boundingBox).map({ $0.x + $0.width }).max(),
                  let left = b.parts.compactMap(\.boundingBox).map(\.x).min(), left > right,
                  abs(a.center - b.center) <= min(a.height, b.height) * (summary ? 1.75 : 1) else { return nil }
            return abs(a.center - b.center) / min(a.height, b.height)
        }
        // Rows are ordered. Only immediate neighbors can match without crossing a row.
        func nearest(_ target: Int, reversed: Bool) -> Int? {
            let neighbors = [target - 1, target + 1].filter(input.indices.contains)
            let candidates = neighbors.compactMap { i -> (Int, Double)? in
                (reversed ? distance(target, i) : distance(i, target)).map { (i, $0) }
            }.sorted { $0.1 < $1.1 }
            guard let best = candidates.first, candidates.count == 1 || candidates[1].1 - best.1 > 0.25 else { return nil }
            return best.0
        }
        var pairs: [(description: Int, price: Int)] = []
        for p in candidates {
            guard let d = nearest(p, reversed: false), nearest(d, reversed: true) == p else { continue }
            pairs.append((d, p))
        }
        // A tilted receipt can put a price halfway between two labels. Only
        // break that tie at the end of a repeated, aligned two-column run.
        if recoverTiltedTotal {
            for d in summaries where d >= 7 && summaryLabel(input[d].text)?.kind == .total {
                let p = d - 1
                guard let gap = distance(d, p), gap <= 0.85,
                      !pairs.contains(where: { $0.description == d || $0.price == p }),
                      nearest(p, reversed: false) == nil,
                      summaryAmountSyntaxIsClear(input[d].text + " " + input[p].text),
                      !input.indices.contains(d + 1) || distance(d, d + 1) == nil,
                      let label = input[d].parts.first?.boundingBox,
                      let price = input[p].parts.first?.boundingBox, price.x >= 0.5 else { continue }
                let aligned = stride(from: d, through: d - 6, by: -2).allSatisfy { k in
                    let a = input[k], b = input[k - 1]
                    guard a.parts.count == 1, b.parts.count == 1, summaryPrices[k - 1],
                          let x = a.parts.first?.boundingBox, let y = b.parts.first?.boundingBox,
                          abs(x.x - label.x) < 0.03, x.x + x.width < y.x,
                          abs(y.x + y.width - price.x - price.width) < 0.025,
                          abs((b.center - a.center) / a.height - gap) < 0.22,
                          monetaryTokens(a.text).isEmpty, first(#"\p{L}"#, a.text) != nil,
                          first(metadataPattern, fieldText(a.text)) == nil,
                          first(#"^(?:AMOUNT|PAYMENT|PAID|CARD|INTERAC|AMEX)\b"#, fieldText(a.text)) == nil
                    else { return false }
                    // A separate tip can precede the total. Require its own
                    // aligned amount and an explicit tax row above it.
                    if first(#"^TIP\b"#, fieldText(a.text)) != nil {
                        return k == d - 2 && first(#"^(?:HST|GST|PST|QST|TPS|TVQ|SALES TAX|TAX(?:ES)?)\b"#,
                                                   fieldText(input[k - 2].text)) != nil
                    }
                    return k == d || summaryLabel(a.text)?.kind != .total
                }
                if aligned { pairs.append((d, p)) }
            }
        }
        let supported = knownRetailer ? Set<Int>() : supportedPriceColumn(input, pairs: pairs)
        var merged: [Int: Row] = [:], consumed = Set<Int>()
        for (d, p) in pairs {
            guard knownRetailer || summaries.contains(d) || supported.contains(d)
                    || bracketedPrice(input, label: d, price: p) else {
                unresolved?(input[d], input[p])
                continue
            }
            var row = input[d]; row.text += " " + input[p].text; row.ids += input[p].ids; row.parts += input[p].parts
            merged[d] = row; consumed.insert(p)
        }
        let paired = input.indices.compactMap { consumed.contains($0) ? nil : (merged[$0] ?? input[$0]) }
        return knownRetailer ? purchaseContinuationRows(paired) : paired
    }

    /// A detached pair between two complete purchases can inherit their column
    /// alignment. Require independent boxes for both surrounding printed prices.
    private static func bracketedPrice(_ rows: [Row], label: Int, price: Int) -> Bool {
        let lower = min(label, price) - 1, upper = max(label, price) + 1
        let description = rows[label], value = rows[price]
        let excluded = #"^(?:TAX|HST|GST|PST|QST|TVQ|TPS|SALES TAX|TIP|FEE|RETURN|REFUND|DISCOUNT|COUPON|DEPOSIT|ADJUSTMENT|AMOUNT)\b"#
        guard first(excluded, fieldText(description.text)) == nil,
              rows.indices.contains(lower), rows.indices.contains(upper),
              let left = description.parts.first?.boundingBox?.x,
              let right = value.parts.last?.boundingBox,
              right.x >= 0.55, right.x - left >= 0.3,
              first(#"^\$?\d{1,7}[.,]\d{2}(?:\s*[AEHN])?$"#, value.text) != nil else { return false }
        let h = min(description.height, value.height)
        for index in [lower, upper] {
            let neighbor = rows[index]
            guard first(excluded, fieldText(neighbor.text)) == nil,
                  neighbor.parts.count >= 2, first(#"\p{L}"#, neighbor.parts[0].text) != nil, abs(neighbor.center - description.center) <= 3 * h,
                  first(metadataPattern, fieldText(neighbor.text)) == nil, summaryLabel(neighbor.text) == nil,
                  monetaryTokens(neighbor.text).count == 1,
                  let start = neighbor.parts.first?.boundingBox,
                  let end = neighbor.parts.last, let box = end.boundingBox,
                  first(#"^\$?\d{1,7}[.,]\d{2}(?:\s*[AEHN])?$"#, end.text) != nil,
                  abs(start.x - left) <= 0.035, abs(box.x + box.width - right.x - right.width) <= 0.025
            else { return false }
        }
        return true
    }

    /// For unfamiliar stores, require three consecutive independent pairs in a
    /// common layout. Price values and receipt totals never vote for a match.
    private static func supportedPriceColumn(_ rows: [Row], pairs: [(description: Int, price: Int)]) -> Set<Int> {
        guard pairs.count >= 3 else { return [] }
        struct Sample {
            let index: Int
            let left, right, offset, height: Double
        }
        var supported = Set<Int>()
        var window: [Sample] = []
        for (d, p) in pairs {
            let label = rows[d], amount = rows[p]
            let height = min(label.height, amount.height)
            let text = fieldText(label.text)
            guard summaryLabel(text) == nil,
                  first(#"^(?:HST|GST|PST|QST|TPS|TVQ|TAX|TAXES|DISCOUNT|COUPON|DEPOSIT|ADJUSTMENT|TIP|FEE|REFUND|RETURN)\b"#, text) == nil,
                  first(#"^\$?\d{1,7}[.,]\d{2}(?:\s*[AEHN])?$"#, amount.text) != nil,
                  let left = label.parts.compactMap(\.boundingBox).map(\.x).min(),
                  let right = amount.parts.compactMap(\.boundingBox).map({ $0.x + $0.width }).max(),
                  right >= 0.60, right - left >= 0.35 else {
                window.removeAll()
                continue
            }
            window.append(Sample(index: d, left: left, right: right,
                                 offset: (label.center - amount.center) / height, height: height))
            guard window.count == 3 else { continue }
            defer { window.removeFirst() }
            let anchor = window[1]
            guard window.allSatisfy({ sample in
                let gap = abs(rows[sample.index].center - rows[anchor.index].center)
                return (sample.index == anchor.index ||
                        (abs(sample.index - anchor.index) == 2 && gap <= 4 * min(sample.height, anchor.height)))
                    && abs(sample.left - anchor.left) <= 0.04
                    && abs(sample.right - anchor.right) <= 0.025
                    && abs(sample.offset - anchor.offset) <= 0.20
            }) else { continue }
            supported.formUnion(window.map(\.index))
        }
        return supported
    }

    static func extensionMatches(_ quantity: ReceiptDecimal, rate: Int64, amount: Int64) -> Bool {
        guard rate >= 0, amount >= 0 else { return false }
        let (product, overflow) = rate.multipliedReportingOverflow(by: quantity.coefficient)
        let divisor = (0..<quantity.scale).reduce(Int64(1)) { value, _ in value * 10 }
        guard !overflow else { return false }
        // Check the printed extension using exact rational half-up cent rounding; never fill a missing price.
        let rounded = product / divisor + (2 * (product % divisor) >= divisor ? 1 : 0)
        return rounded == amount
    }
    static func linkedQuantity(_ rateRow: Row, purchase: Row, amount: Int64) -> ReceiptDecimal? {
        guard rateRow.height > 0, purchase.height > 0, rateRow.center > purchase.center,
              rateRow.center - purchase.center <= 2 * min(rateRow.height, purchase.height),
              let q = first(quantityPattern, rateRow.text).flatMap(printedQuantity), unitsAgree(rateRow.text),
              monetaryTokens(rateRow.text).count == 1,
              let rate = firstPrintedMoney(rateRow.text),
              extensionMatches(q, rate: rate, amount: amount) else { return nil }
        return q
    }

    /// A following weight/rate row must contain its own printed extension.
    /// Relative geometry and explicit units establish the group; totals never supply a price.
    private static func recoverWeightedExtensions(_ parsed: inout ParsedReceipt, rows: [Row]) {
        guard let merchant = parsed.merchant, ReceiptMerchantDirectory.match(merchant) != nil,
              rows.count > 1 else { return }
        let order = Dictionary(rows.enumerated().flatMap { index, row in row.ids.map { ($0, index) } }, uniquingKeysWith: min)
        for index in 0..<(rows.count - 1) {
            let head = rows[index], tail = rows[index + 1]
            let description = head.text.trimmingCharacters(in: .whitespacesAndNewlines)
            // Do not recover purchases from a payment/total footer.
            guard !rows[..<index].contains(where: {
                (summaryLabel($0.text)?.kind == .total && !monetaryTokens($0.text).isEmpty)
                    || first(#"^(?:CASH|VISA|MASTERCARD|DEBIT|CREDIT|CHANGE|TENDER)\b"#, fieldText($0.text)) != nil
            }) else { continue }
            let syntax = #"^\d+(?:\.\d+)?\s*(?:KG|LB|LBS)\s*@\s*\$?\d+\.\d{2}\s*/\s*(?:KG|LB|LBS)\s+(?:[A-Z]\s+)?\$?\d+\.\d{2}\s*$"#
            guard first(syntax, tail.text.uppercased()) != nil,
                  monetaryTokens(description).isEmpty, first(quantityPattern, description) == nil,
                  first(#"\p{L}"#, description) != nil, summaryLabel(description) == nil,
                  first(metadataPattern, fieldText(description)) == nil,
                  first(#"^(?:HST|GST|PST|TAX|DISCOUNT|COUPON|DEPOSIT|ADJUSTMENT)\b"#, fieldText(description)) == nil,
                  ReceiptParser.merchant(description) == nil, dateCandidates(description).isEmpty,
                  first(#"^(?:PRODUCE|MEAT|MEATS|DAIRY|SEAFOOD|BAKERY|GROCERY|GROCERIES)(?:\s+DEPARTMENT)?$"#, fieldText(description)) == nil,
                  head.height > 0, tail.height > 0, head.center > tail.center,
                  head.center - tail.center <= min(head.height, tail.height) * 1.5,
                  let hx = head.parts.compactMap(\.boundingBox).map(\.x).min(),
                  let tx = tail.parts.compactMap(\.boundingBox).map(\.x).min(), tx > hx,
                  let qText = first(#"^\d+(?:\.\d+)?"#, tail.text), let q = ExactInput.decimal(qText),
                  let unit = printedUnit(tail.text),
                  let rateUnit = first(#"/\s*(?:KG|LBS|LB)\b"#, tail.text.uppercased()),
                  rateUnit.replacingOccurrences(of: "/", with: "").trimmingCharacters(in: .whitespaces) == unit else { continue }
            let tokens = monetaryTokens(tail.text)
            guard tokens.count == 2, let rr = Range(tokens[0].range, in: tail.text),
                  let ar = Range(tokens[1].range, in: tail.text),
                  let rate = printedMoney(String(tail.text[rr])), let amount = printedMoney(String(tail.text[ar])),
                  extensionMatches(q, rate: rate, amount: amount) else { continue }
            let ids = head.ids + tail.ids
            guard !parsed.lines.contains(where: { !Set($0.sourceLineIDs).isDisjoint(with: ids) }) else { continue }
            var line = ParsedReceipt.Line(kind: "purchase", description: description, amount: amount, quantity: q, sourceLineIDs: ids)
            line.sku = printedSKU(description); line.unit = unit; line.unitPrice = rate
            let position = parsed.lines.firstIndex { existing in
                existing.sourceLineIDs.compactMap { order[$0] }.min().map { $0 > index } ?? false
            } ?? parsed.lines.endIndex
            parsed.lines.insert(line, at: position)
            let resolved = Set(ids)
            parsed.issues.removeAll { issue in
                ["unpriced_source_row", "quantity_association_uncertain"].contains(issue.code)
                    && !issue.sourceLineIDs.isEmpty && Set(issue.sourceLineIDs).isSubset(of: resolved)
            }
        }
    }

    /// Recover only the verified split count/rate/extension layout. Original OCR is immutable.
    private static func recoverExplicitCountExtensions(_ parsed: inout ParsedReceipt, rows: [Row]) {
        guard let merchant = parsed.merchant, ReceiptMerchantDirectory.match(merchant) != nil else { return }
        guard rows.count > 1 else { return }
        let order = Dictionary(rows.enumerated().flatMap { index, row in row.ids.map { ($0, index) } }, uniquingKeysWith: min)
        for index in 0..<(rows.count - 1) {
            let head = rows[index], tail = rows[index + 1]
            // Explicit repeated count and long SKU, followed immediately by a complete printed extension.
            // A multi-observation head can contain an unrelated row absorbed by grouping.
            guard head.parts.count == 1, let countPrefix = ReceiptParser.first(#"^\(\d+\)\s*"#, head.text),
                 let countText = ReceiptParser.first(#"\d+"#, countPrefix),
                 let quantity = ExactInput.decimal(countText),
                 ReceiptParser.monetaryTokens(head.text).isEmpty,
                 ReceiptParser.printedSKU(String(head.text.dropFirst(countPrefix.count))) != nil,
                 ReceiptParser.first(#"^\d+\s*@\s*\$?\d+\.\d{2}\s+\$?\d+\.\d{2}\s*$"#, tail.text) == tail.text,
                 ReceiptParser.first(#"^\d+"#, tail.text) == countText,
                 head.height > 0, tail.height > 0,
                 head.center > tail.center,
                 head.center - tail.center <= min(head.height, tail.height) * 1.5,
                 let hx = head.parts.compactMap(\.boundingBox).map(\.x).min(),
                 let tx = tail.parts.compactMap(\.boundingBox).map(\.x).min(), tx > hx else { continue }
            let tokens = ReceiptParser.monetaryTokens(tail.text)
            guard tokens.count == 2,
                 let rr = Range(tokens[0].range, in: tail.text), let ar = Range(tokens[1].range, in: tail.text),
                 let rate = ReceiptParser.printedMoney(String(tail.text[rr])),
                 let amount = ReceiptParser.printedMoney(String(tail.text[ar])),
                 ReceiptParser.extensionMatches(quantity, rate: rate, amount: amount) else { continue }
            let ids = head.ids + tail.ids
            guard !parsed.lines.contains(where: { !Set($0.sourceLineIDs).isDisjoint(with: ids) }) else { continue }
            // The repeated count is a separate quantity field; retain all product text and trailing codes.
            // Original text remains in the linked OCR evidence.
            var line = ParsedReceipt.Line(kind: "purchase", description: String(head.text.dropFirst(countPrefix.count)), amount: amount,
                                         quantity: quantity, sourceLineIDs: ids)
            line.sku = ReceiptParser.printedSKU(String(head.text.dropFirst(countPrefix.count)))
            line.unitPrice = rate
            // Insert at the source position without reordering any existing purchases.
            let position = parsed.lines.firstIndex { existing in
                existing.sourceLineIDs.compactMap { order[$0] }.min().map { $0 > index } ?? false
            } ?? parsed.lines.endIndex
            parsed.lines.insert(line, at: position)
            let resolved = Set(ids)
            parsed.issues.removeAll { issue in
                ["unpriced_source_row", "quantity_association_uncertain"].contains(issue.code)
                    && !issue.sourceLineIDs.isEmpty && Set(issue.sourceLineIDs).isSubset(of: resolved)
            }
        }
    }

    private static func merchantHeader(in grouped: [Row]) -> ArraySlice<Row> {
        grouped.prefix(12).prefix {
            matches(moneyPattern, $0.text).isEmpty && summaryLabel($0.text) == nil
                && first(#"^(?:DEBIT|CREDIT|PAYMENT|THANK\s+YOU)\b"#, fieldText($0.text)) == nil
        }
    }

    /// Offer a few initial observations for an explicit merchant correction while
    /// keeping retailer routing and the original extraction independent.
    static func merchantHeadingCandidates(from observations: [ReceiptOCRLine]) -> [ReceiptOCRLine] {
        let labels = #"^(?:DATE|TIME|TEL|PHONE|FAX|CASHIER|REGISTER|TERMINAL|TRANSACTION|RECEIPT|INVOICE|ORDER|STORE|LOCATION|MEMBER|GST|HST|PST|QST)\s*(?:[:#]|\d|NO\b)"#
        let contact = #"^\d+\s+\p{L}|https?://|www\.|@|\b\d{3}[- .]\d{3}[- .]\d{4}\b|\b[A-Z]\d[A-Z][ -]?\d[A-Z]\d\b"#
        var seen = Set<String>()
        var candidates: [ReceiptOCRLine] = []
        for row in merchantHeader(in: rows(observations)) {
            for observation in row.parts {
                let text = fieldText(observation.text).trimmingCharacters(in: .whitespacesAndNewlines)
                guard text.count <= 64, text.filter(\.isLetter).count >= 2,
                      !text.contains(where: \.isNewline), ExactInput.currency(text) == nil,
                      dateCandidates(text).isEmpty, first(labels, text) == nil, first(contact, text) == nil,
                      seen.insert(text.lowercased()).inserted else { continue }
                candidates.append(observation)
                if candidates.count == 3 { return candidates }
            }
        }
        return candidates
    }

    /// Identify repeated price-column flags from independent OCR boxes. A
    /// marker stays literal metadata and never establishes a tax rate.
    private static func priceFlags(_ rows: [Row]) -> [UUID: String] {
        var samples: [String: [(id: UUID, right: Double)]] = [:]
        for row in rows {
            guard row.parts.count >= 2, let part = row.parts.last, let box = part.boundingBox,
                  box.x > 0.45, monetaryTokens(row.text).count == 1,
                  let price = first(moneyPattern, part.text) else { continue }
            let text = part.text.trimmingCharacters(in: .whitespaces)
            guard first(#"\p{L}"#, row.parts.dropLast().map(\.text).joined(separator: " ")) != nil,
                  summaryLabel(row.text) == nil, first(metadataPattern, fieldText(row.text)) == nil else { continue }
            let flag = text.replacingOccurrences(of: price, with: "").trimmingCharacters(in: .whitespaces)
            guard first(#"^[A-Z]$"#, flag) != nil, flag == flag.uppercased(),
                  !"SMLXG".contains(flag),
                  text == flag + " " + price || text == price + " " + flag || text == price + flag else { continue }
            samples[flag, default: []].append((part.id, box.x + box.width))
        }
        var flags = [UUID: String]()
        for (flag, group) in samples where group.count >= 2 {
            let sorted = group.sorted { $0.right < $1.right }
            for (a, b) in zip(sorted, sorted.dropFirst()) where b.right - a.right <= 0.035 {
                flags[a.id] = flag
                flags[b.id] = flag
            }
        }
        return flags
    }

    static func parse(_ observations: [ReceiptOCRLine]) -> ParsedReceipt {
        parseRows(observations, grouped: rows(observations))
    }

    static func parseRows(_ observations: [ReceiptOCRLine], grouped: [Row], recoverTiltedTotal: Bool = true, linkPurchases: Bool = true, fiscal: Bool = true) -> ParsedReceipt {
        var result = ParsedReceipt()
        // The early header can select a retailer when its matches agree.
        let merchantEvidence = merchantHeader(in: grouped).compactMap { row in
            ReceiptMerchantDirectory.match(row.text).map { (match: $0, ids: row.ids) }
        }
        let identities = Set(merchantEvidence.map { $0.match.identity })
        let merchantMatch = identities.count == 1 ? merchantEvidence.first?.match : nil
        result.merchant = merchantMatch?.displayName
        if identities.count > 1 {
            result.issues.append(.init(code: "merchant_conflicting",
                sourceLineIDs: merchantEvidence.flatMap(\.ids), detail: nil))
        }
        var amountEvidence: [UUID] = []
        var finished = false, pendingQuantity: Row?
        var totals: [(Int64, [UUID])] = [], subtotals: [(Int64, [UUID])] = []
        var totalAmbiguous = false, subtotalAmbiguous = false
        var dates: [(ReceiptDate, [UUID])] = []
        var currencies: [(ReceiptCurrency, [UUID])] = []
        var aggregateTaxes = Set<UUID>()
        var numericCostcoCoupons: Set<UUID> = []
        func issue(_ code: String, _ ids: [UUID]) { result.issues.append(.init(code: code, sourceLineIDs: ids, detail: nil)) }
        if observations.contains(where: { $0.boundingBox == nil }) {
            issue("geometry_incomplete", observations.filter { $0.boundingBox == nil }.map(\.id))
        }
        let itemRows = linkPurchases ? barcodeRows(grouped) : grouped
        let interpreted = interpretationRows(fiscal ? fiscalRows(itemRows) : itemRows, knownRetailer: merchantMatch != nil,
                                             recoverTiltedTotal: recoverTiltedTotal)
        let flags = priceFlags(interpreted)
        // A short leading number is not sufficient. Require another distinct
        // code at the same left margin and keep the complete printed text.
        let productCodes = interpreted.compactMap { row -> (String, Double)? in
            guard let code = first(#"^(?!19\d\d\b|20\d\d\b)\d{4,14}(?=\s+\p{L})"#, row.text),
                  let x = row.parts.first?.boundingBox?.x,
                  monetaryTokens(row.text).count == 1 else { return nil }
            return (code, x)
        }
        for (rowIndex, row) in interpreted.enumerated() {
            let text = discountText(row.text.trimmingCharacters(in: .whitespacesAndNewlines)), upper = fieldText(text)
            // Pending quantity belongs only to the next purchase; every intervening boundary clears it.
            let previousQuantity = pendingQuantity; pendingQuantity = nil
            var quantityLinked = false
            defer { if let previousQuantity, !quantityLinked { issue("quantity_association_uncertain", previousQuantity.ids) } }
            // Codes in an unpriced header/footer or explicit summary/currency row are
            // evidence. A priced product named CAD/USD must not select the currency.
            let payment = fiscal && upper.contains(where: \.isNumber) ? settlement(row, upper: upper) : nil
            let currencyContext = payment != nil || matches(moneyPattern, text).isEmpty
                || summaryLabel(text) != nil || first(#"^CURRENCY\b"#, upper) != nil
                || first(#"^(?:CAD|USD|HKD|EUR|GBP|CNY|JPY)\s*\$?\s*[^\p{L}]*$"#, upper) != nil
            // A currency/amount observation can share a grouped row with a payment
            // label. Inspect that self-contained observation without borrowing meaning
            // from the neighbouring text or treating a product name as currency.
            for part in row.parts {
                let value = fieldText(part.text)
                if first(#"^(?:CAD|USD|HKD|EUR|GBP|CNY|JPY)\s*\$?\s*[^\p{L}]*$"#, value) != nil,
                   let code = first(#"^[A-Z]{3}"#, value), let currency = ExactInput.currency(code) {
                    currencies.append((currency, [part.id]))
                }
            }
            if currencyContext {
                for code in ExactInput.currencies.keys.sorted() {
                    if first("\\b" + code + "\\b", upper) != nil, let currency = ExactInput.currency(code) {
                        currencies.append((currency, row.ids))
                    }
                }
                for (symbol, code) in [(#"CA\$"#, "CAD"), (#"US\$"#, "USD"), (#"HK\$"#, "HKD")] {
                    if first(symbol, upper) != nil, let currency = ExactInput.currency(code) { currencies.append((currency, row.ids)) }
                }
            }
            if let payment {
                if result.settlements == nil { result.settlements = [] }
                result.settlements?.append(payment)
                if payment.role == .amount { amountEvidence += row.ids }
                else { finished = true }
                continue
            }
            let candidates = dateCandidates(text, noFrills: merchantMatch?.identity == .noFrills)
            for (date, orderCheck) in candidates {
                dates.append((date, row.ids)); if orderCheck { issue("date_order_check", row.ids) }
            }
            if (merchant(text) != nil && matches(moneyPattern, text).isEmpty) || !candidates.isEmpty { continue }
            let tokens = monetaryTokens(text)
            // A transaction amount can be a partial payment. Link it for review only.
            if first(#"^AMOUNT\s*:?\s*\$?\s*\d{1,7}[.,]\d{2}$"#, upper) != nil {
                amountEvidence += row.ids
                continue
            }
            let summaryField = summaryLabel(text)
            let summary = summaryField != nil
            let tax = (fiscal && upper.hasPrefix("GST/HST ")) || first(#"^(?:[A-Z]\s*=\s*)?(?:HST|GST|PST|QST|TPS|TVQ|SALES TAX|TAX(?:ES)?)(?=\s|:|$)"#, upper) != nil
            if fiscal && tax && upper.contains("@") {
                issue("tax_rate_review", row.ids)
                continue
            }
            let adjustment = first(discountLabel, upper) != nil || first(#"^(?:DEPOSIT|ADJUSTMENT)\b"#, upper) != nil
            // A complete final-total label establishes the footer boundary even
            // when its amount needs review. Subtotals can precede another department.
            if summaryField?.kind == .total && !tokens.isEmpty { finished = true }
            if !summary && first(metadataPattern, upper) != nil {
                // Payment is a terminal boundary even if the total itself is unreadable.
                if !tokens.isEmpty, first(#"^(?:CASH|VISA|MASTERCARD|DEBIT|CREDIT|CHANGE|TENDER)(?:\s+(?:CARD|PAID|TENDERED))?\s*[:$\d., -]+$"#, upper) != nil { finished = true }
                continue
            }
            if finished && !summary && !tax && !adjustment { continue }
            guard let last = tokens.last, let range = Range(last.range, in: text),
                  let amount = printedMoney(String(text[range])) else {
                if first(#"\d+[.,]\d+"#, text) != nil { issue("amount_unparsed_check_source", row.ids) }
                if first("^" + quantityPattern, upper) != nil && !finished { pendingQuantity = row }
                else if !finished && !summary && first(#"\p{L}"#, text) != nil { issue("unpriced_source_row", row.ids) }
                continue
            }
            let prefix = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            if summary {
                // The new decimal-comma path does not promote signed summaries until
                // their refund/return context is established. Preserve established dot
                // decimal behavior and never remove a printed or OCR trailing sign.
                let decimalComma = String(text[range]).contains(",") && !String(text[range]).contains(".")
                guard !decimalComma || amount >= 0 else {
                    issue("negative_summary_check_source", row.ids)
                    if summaryField?.kind == .subtotal { subtotalAmbiguous = true }
                    else { totalAmbiguous = true }
                    continue
                }
                guard tokens.count == 1 else {
                    issue("summary_amount_ambiguous", row.ids)
                    if summaryField?.kind == .subtotal { subtotalAmbiguous = true }
                    else { totalAmbiguous = true }
                    continue
                }
                guard summaryAmountSyntaxIsClear(text) else {
                    issue("summary_amount_ambiguous", row.ids)
                    if summaryField?.kind == .subtotal { subtotalAmbiguous = true }
                    else { totalAmbiguous = true }
                    continue
                }
                if summaryField?.kind == .subtotal { subtotals.append((amount, row.ids)) }
                else {
                    totals.append((amount, row.ids))
                    finished = true
                }
                continue
            }
            // A standalone rate never supplies a purchase or a calculated extension.
            if first("^" + quantityPattern, upper) != nil { pendingQuantity = row; continue }
            // Costco prints coupon code / item code on signed discount rows.
            let owner = linkPurchases && !finished && rowIndex > 0 && amount < 0 && tokens.count == 1
                ? adjacentCoupon(row, previous: interpreted[rowIndex - 1], purchase: result.lines.last,
                                 amount: amount, prefix: prefix) : nil
            let costcoCoupon = result.merchant == "COSTCO" && amount < 0 && tokens.count == 1
                && ReceiptDiscountReferences.costcoItemCode(in: prefix) != nil
            guard !prefix.isEmpty, owner != nil || costcoCoupon || first(#"\p{L}"#, prefix) != nil else {
                issue("unpaired_amount", row.ids); continue
            }
            let inlineQuantity = first(quantityPattern, prefix)
            let inlineRate = inlineQuantity.map { first(#"[X×@]"#, $0) != nil } == true
                || (inlineQuantity != nil && first(#"(?:KG|LBS?)\s*@"#, prefix) != nil)
            var unitPrice: Int64?
            if tokens.count > 1 {
                guard tokens.count == 2, let qText = inlineQuantity,
                      let q = printedQuantity(qText), unitsAgree(prefix), matches(quantityPattern, prefix).count == 1,
                      let qRange = prefix.range(of: qText), let rateRange = Range(tokens[0].range, in: text),
                      qRange.upperBound <= rateRange.lowerBound,
                      let rate = printedMoney(String(text[rateRange])), extensionMatches(q, rate: rate, amount: amount) else {
                    issue("item_amount_ambiguous", row.ids); continue
                }
                unitPrice = rate
            } else if inlineRate { issue("extension_missing", row.ids); continue }
            let suffix = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            var marker = suffix
            var itemName = prefix
            let flag = !tax && !adjustment && amount >= 0 ? row.parts.last.flatMap { flags[$0.id] } : nil
            if suffix.isEmpty, let flag, prefix.hasSuffix(" " + flag) {
                itemName = String(prefix.dropLast(flag.count + 1))
                marker = flag
            }
            if !suffix.isEmpty && flag != suffix && first(#"^[AEHN]$"#, suffix) == nil { issue("item_amount_ambiguous", row.ids); continue }
            var quantity = inlineQuantity.flatMap(printedQuantity)
            var unit = printedUnit(prefix)
            var qIDs: [UUID] = []
            if let previousQuantity, inlineQuantity == nil, !tax, !adjustment, amount >= 0 {
                if let q = linkedQuantity(previousQuantity, purchase: row, amount: amount) {
                    quantity = q; qIDs = previousQuantity.ids; quantityLinked = true
                    unitPrice = firstPrintedMoney(previousQuantity.text)
                    unit = printedUnit(previousQuantity.text)
                    issue("quantity_association_check", previousQuantity.ids + row.ids)
                }
            }
            var kind = tax ? "tax" : (amount < 0 ? "discount" : "purchase")
            if adjustment { kind = upper.hasPrefix("DEPOSIT") ? "deposit" : (amount < 0 ? "discount" : "other") }
            if adjustment && amount >= 0 && !upper.hasPrefix("DEPOSIT") { issue("adjustment_sign_check", row.ids) }
            var line = ParsedReceipt.Line(kind: kind, description: itemName, amount: amount, quantity: quantity, sourceLineIDs: qIDs + row.ids)
            if kind == "purchase" {
                line.sku = printedSKU(prefix); line.unitPrice = unitPrice; line.unit = unit
                if line.sku == nil, let code = first(#"^(?!19\d\d\b|20\d\d\b)\d{4}(?=\s+\p{L})"#, prefix),
                   first(#"^\d{4}\s+(?:ML|L|G|KG|OZ|LB|CT|PCS|X)\b"#, prefix) == nil,
                   let x = row.parts.first?.boundingBox?.x,
                   productCodes.contains(where: { $0.0 != code && abs($0.1 - x) < 0.035 }) {
                    line.sku = code
                }
                line.taxMarker = marker.isEmpty ? nil : marker.uppercased()
            }
            if kind == "tax" {
                line.rate = printedTaxRate(prefix)
                if fiscal, let original = row.parts.first,
                   first(#"^(?:TOTAL TAX|SALES TAX TOTAL)\b"#, fieldText(original.text)) != nil {
                    aggregateTaxes.insert(line.id)
                }
            }
            if kind == "discount", first(#"^(?:ORDER|BASKET|SUBTOTAL)\s+(?:DISCOUNT|COUPON)$"#, fieldText(prefix)) != nil {
                line.discountScope = .subtotal
            }
            if let owner { line.discountScope = .item(owner) }
            else if costcoCoupon { numericCostcoCoupons.insert(line.id) }
            result.lines.append(line)
        }
        if let pendingQuantity { issue("quantity_association_uncertain", pendingQuantity.ids) }
        func resolved(_ values: [(Int64, [UUID])], code: String) -> Int64? {
            guard let value = values.first?.0 else { return nil }
            guard values.allSatisfy({ $0.0 == value }) else { issue(code, Array(Set(values.flatMap { $0.1 })).sorted { $0.uuidString < $1.uuidString }); return nil }
            return value
        }
        if let currency = currencies.first?.0 {
            if currencies.allSatisfy({ $0.0 == currency }) { result.currency = currency }
            else { issue("currency_conflicting", Array(Set(currencies.flatMap { $0.1 })).sorted { $0.uuidString < $1.uuidString }) }
        }
        result.subtotal = subtotalAmbiguous ? nil : resolved(subtotals, code: "subtotal_conflicting")
        result.total = totalAmbiguous ? nil : resolved(totals, code: "total_conflicting")
        if fiscal {
            if !aggregateTaxes.isEmpty, result.lines.contains(where: { $0.kind == "tax" && !aggregateTaxes.contains($0.id) }) {
                let evidence = result.lines.filter { aggregateTaxes.contains($0.id) }.flatMap(\.sourceLineIDs)
                issue("tax_summary_review", evidence)
                result.lines.removeAll { aggregateTaxes.contains($0.id) }
            }
            let taxes = result.lines.filter { $0.kind == "tax" }
            if currencies.isEmpty {
                let canadian = taxes.filter { first(#"\b(?:HST|PST|QST|TVQ)\b"#, $0.description) != nil }
                if !canadian.isEmpty {
                    result.suggestedCurrency = .cad
                    issue("currency_tax_context", canadian.flatMap(\.sourceLineIDs))
                }
            }
            if let total = result.total {
                let tenders = result.settlements?.filter { $0.role != .amount } ?? []
                if tenders.count == 1, let card = tenders.first, card.role == .card, card.amount != total {
                    issue("card_total_review", totals.flatMap { $0.1 } + card.sourceLineIDs)
                }
                if let subtotal = result.subtotal, !taxes.isEmpty,
                   subtotals.count == 1, let anchor = subtotals.first?.1.first,
                   let index = interpreted.firstIndex(where: { $0.ids.contains(anchor) }),
                   !result.lines.contains(where: { line in
                       line.kind != "tax" && interpreted.dropFirst(index + 1).contains { row in
                           row.ids.contains(where: line.sourceLineIDs.contains)
                       }
                   }),
                   taxes.reduce(Decimal(subtotal), { $0 + Decimal($1.amount) }) != Decimal(total) {
                    issue("summary_math_review", subtotals.flatMap { $0.1 } + taxes.flatMap(\.sourceLineIDs) + totals.flatMap { $0.1 })
                }
            }
        }
        if result.total == nil, !amountEvidence.isEmpty {
            issue("sale_amount_review", amountEvidence)
        }
        if let date = dates.first?.0 {
            if dates.allSatisfy({ $0.0 == date }) { result.date = date } else { issue("date_conflicting", Array(Set(dates.flatMap { $0.1 })).sorted { $0.uuidString < $1.uuidString }) }
        }
        recoverExplicitCountExtensions(&result, rows: grouped)
        recoverWeightedExtensions(&result, rows: grouped)
        if linkPurchases { recoverPurchaseLinks(&result, rows: grouped) }
        if result.lines.contains(where: { $0.kind == "discount" }) {
            let references = ReceiptDiscountReferences(merchant: result.merchant, items: result.fields().items)
            var unresolved: Set<UUID> = []
            for index in result.lines.indices where result.lines[index].kind == "discount" {
                let discount = result.lines[index]
                if let item = references.itemID(for: discount.description) {
                    result.lines[index].discountScope = .item(item)
                } else if numericCostcoCoupons.contains(discount.id) {
                    issue("unpaired_amount", discount.sourceLineIDs)
                    unresolved.insert(discount.id)
                }
            }
            result.lines.removeAll { unresolved.contains($0.id) }
        }
        for (missing, code) in [(result.merchant == nil, "merchant_missing"), (result.date == nil, "date_missing"), (result.currency == nil, "currency_missing"), (result.total == nil, "total_missing")] where missing { issue(code, []) }
        issue("source_review_required", observations.map(\.id))
        return result
    }
    static func extraction(_ result: OCRResult, recognizer: String = "Apple Vision accurate",
                           interpretation: ParsedReceipt? = nil) throws -> ReceiptExtraction {
        let parsed = interpretation ?? parse(result.lines)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return ReceiptExtraction(capturedAt: Date(), recognizer: recognizer, recognizerVersion: String(result.revision),
            parser: "Deterministic retailer Swift parser", parserVersion: version, rawOCR: result.lines,
            rawParserOutput: try encoder.encode(parsed), fields: parsed.fields(), issues: parsed.issues, readingEvidence: result.readingEvidence)
    }
}
