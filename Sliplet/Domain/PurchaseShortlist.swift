import Foundation

struct PurchaseShortlist: Sendable {
    enum Reason: String, Sendable {
        case name = "Matching names"
        case storeCode = "Matching store code"
        case spelling = "Similar spelling"
        case package = "Similar labels"
        case codes = "Different codes"
        var needsReview: Bool { self != .name && self != .storeCode }
    }

    struct Candidate: Sendable {
        let first: PurchaseEvidence
        let second: PurchaseEvidence
        let reason: Reason
        let input: PurchaseMatchBatch.Pair
    }

    private struct Row {
        let evidence: PurchaseEvidence
        let name: String
        let code: String?
        let store: String?
        let unit: String?
        let compact: String
        let skeleton: String
        let numbers: [String]
        let volumeOrWeight: Bool
        let decisions: [PurchaseLinkDecision]
        let groups: Set<UUID>
        let blocked: Set<PurchaseEndpoint>

        init(_ record: ReceiptRecord, _ line: ReceiptLine, _ evidence: PurchaseEvidence) {
            self.evidence = evidence
            store = Self.fold(record.current.fields.merchant)
            code = Self.fold(line.sku)
            unit = Self.fold(line.unit)
            name = Self.fold(line.description) == nil ? "" : Self.fold(line.paperName) ?? ""
            let normalized = name
                .replacingOccurrences(of: #"\b(kilograms?|kgs)\b"#, with: "kg", options: .regularExpression)
                .replacingOccurrences(of: #"\b(milliliters?|millilitres?)\b"#, with: "ml", options: .regularExpression)
                .replacingOccurrences(of: #"\b(litres?|liters?)\b"#, with: "l", options: .regularExpression)
                .replacingOccurrences(of: "×", with: "x")
                .replacingOccurrences(of: #"(?<=\d)\s*(pk|pack|x)\s*(?=\d)"#, with: "x", options: .regularExpression)
                .replacingOccurrences(of: #"(?<=\p{L})1(?=\p{L})"#, with: "i", options: .regularExpression)
                .replacingOccurrences(of: #"(?<=\p{L})0(?=\p{L})"#, with: "o", options: .regularExpression)
            compact = normalized.filter { $0.isLetter || $0.isNumber || $0 == "%" || $0 == "." }
            numbers = normalized.matches(of: /[0-9]+(?:[.][0-9]+)?%?/).map { String($0.output) }
            volumeOrWeight = normalized.contains(/[0-9]\s*(?:kg|g|lb|oz|ml|l)\b/)
            skeleton = compact.filter { $0.isLetter && !"aeiou".contains($0) }
            var excluded = Set<PurchaseEndpoint>()
            decisions = record.purchaseLinks?.decisions ?? []
            for link in decisions where link.verdict == .differentProduct {
                if link.first.endpoint == evidence.endpoint { excluded.insert(link.second.endpoint) }
                if link.second.endpoint == evidence.endpoint { excluded.insert(link.first.endpoint) }
            }
            groups = record.purchaseLinks?.groups(for: evidence) ?? []
            blocked = excluded
        }

        private static func fold(_ text: String?) -> String? {
            guard let text else { return nil }
            let value = text.precomposedStringWithCompatibilityMapping.lowercased()
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            return value.isEmpty ? nil : value
        }

        var keys: [String] {
            var keys = compact.isEmpty ? [] : ["name/" + compact]
            if skeleton.count >= 4 { keys.append("stem/" + skeleton) }
            if let store, let code { keys.append("code/" + store + "/" + code) }
            return keys
        }

        func item(_ alias: String) -> PurchaseMatchBatch.Item {
            .init(name: String(name.prefix(120)), code: code.map { String($0.prefix(40)) },
                  unit: unit.map { String($0.prefix(16)) }, store: alias)
        }

        func reason(with other: Self) -> Reason? {
            guard evidence.endpoint.receiptID != other.evidence.endpoint.receiptID,
                  evidence.assetHash != other.evidence.assetHash, groups.isDisjoint(with: other.groups),
                  !blocked.contains(other.evidence.endpoint), !other.blocked.contains(evidence.endpoint),
                  !name.isEmpty, !other.name.isEmpty else { return nil }
            let sameStore = store != nil && store == other.store
            if numbers != other.numbers {
                // A decimal weight can describe loose goods. Never equate pack counts or fat percentages.
                guard skeleton == other.skeleton, numbers.count == 1, other.numbers.count == 1,
                      numbers[0].contains("."), other.numbers[0].contains("."),
                      volumeOrWeight, other.volumeOrWeight,
                      name.contains(/[0-9]\s*(?:kg|lb)\b/), other.name.contains(/[0-9]\s*(?:kg|lb)\b/) else { return nil }
                return .package
            }
            if let unit, let otherUnit = other.unit, unit != otherUnit { return nil }
            if sameStore, let code, let otherCode = other.code {
                if code == otherCode { return compact == other.compact ? .storeCode : .package }
                guard compact.count >= 5, compact == other.compact else { return nil }
                return .codes
            }
            if compact == other.compact {
                guard sameStore || compact.count >= 5 else { return nil }
                return name == other.name ? .name : .spelling
            }
            guard skeleton == other.skeleton, skeleton.count >= 4,
                  abs(compact.count - other.compact.count) <= 3 else { return nil }
            return .spelling
        }
    }

    let pairs: [Candidate]

    init(records: [ReceiptRecord], eligible: [PurchaseEvidence]) throws {
        let allowed = Dictionary(eligible.map { ($0.endpoint, $0) }, uniquingKeysWith: { first, _ in first })
        var buckets: [String: [Row]] = [:]
        var output: [Candidate] = []
        var seen = Set<PurchaseEndpoint>()
        for record in records {
            try Task.checkCancellation()
            for line in record.current.fields.items {
                let evidence = PurchaseEvidence(record: record, lineID: line.id)
                guard allowed[evidence.endpoint] == evidence, seen.insert(evidence.endpoint).inserted,
                      (line.amount?.minorUnits ?? 0) > 0 else { continue }
                let row = Row(record, line, evidence)
                var peers = Set<PurchaseEndpoint>()
                for key in row.keys {
                    for previous in buckets[key, default: []] {
                        guard !peers.contains(previous.evidence.endpoint),
                              let reason = row.reason(with: previous) else { continue }
                        let confirmed = record.purchaseLinks?.decisions.contains { decision in
                            decision.verdict == .sameProduct && previous.decisions.contains(decision) &&
                            ((decision.first == evidence && decision.second == previous.evidence) ||
                             (decision.second == evidence && decision.first == previous.evidence))
                        } ?? false
                        guard !confirmed else { continue }
                        peers.insert(previous.evidence.endpoint)
                        let sameStore = row.store != nil && row.store == previous.store
                        output.append(Candidate(first: previous.evidence, second: evidence, reason: reason,
                            input: .init(left: previous.item("A"), right: row.item(sameStore ? "A" : "B"))))
                        break
                    }
                    // Keep a common anchor and recent examples. Bounded exemplars avoid all-pairs expansion on frequently bought items.
                    if buckets[key, default: []].count == 8 { buckets[key]?.remove(at: 1) }
                    buckets[key, default: []].append(row)
                }
            }
        }
        pairs = output
    }
}
