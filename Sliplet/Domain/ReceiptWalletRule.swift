import Foundation

struct ReceiptWalletRule: Codable, Hashable, Sendable {
    enum PurchaseDate: Codable, Hashable, Sendable {
        case unknown
        case month(String)
        case day(String)
        case range(start: String, end: String)

        var isValid: Bool {
            switch self {
            case .unknown: true
            case .month(let key): key.count == 7 && Self.isCivilDay(key + "-01")
            case .day(let key): Self.isCivilDay(key)
            case .range(let start, let end): Self.isCivilDay(start) && Self.isCivilDay(end) && start <= end
            }
        }

        private static func isCivilDay(_ value: String) -> Bool {
            !value.isEmpty && ExactInput.dateText(ExactInput.date(value)) == value
        }

        func accepts(_ record: ReceiptRecord) -> Bool {
            let date = record.current.fields.purchaseDate
            switch self {
            case .unknown: return date == nil
            case .month(let key): return ReceiptHistory.monthKey(record) == key
            case .day(let key): return date != nil && ExactInput.dateText(date) == key
            case .range(let start, let end):
                guard let date else { return false }
                let key = ExactInput.dateText(date)
                return start <= key && key <= end
            }
        }
    }

    var merchants: Set<ReceiptHistoryChoice> = []
    var tags: Set<String> = []
    var purchaseDate: PurchaseDate?

    var isEmpty: Bool { merchants.isEmpty && tags.isEmpty && purchaseDate == nil }
    var isValid: Bool { !isEmpty && !merchants.contains(.all) && purchaseDate?.isValid != false }

    func predicate() -> (ReceiptRecord) -> Bool {
        guard isValid else { return { _ in false } }
        let tagKeys = Set(tags.map(ReceiptTags.key))
        return { record in
            let merchant = record.current.fields.merchant.map(ReceiptHistoryChoice.value) ?? .missing
            guard merchants.isEmpty || merchants.contains(merchant) else { return false }
            if !tagKeys.isEmpty && !record.tags.contains(where: { tagKeys.contains(ReceiptTags.key($0)) }) { return false }
            return purchaseDate?.accepts(record) ?? true
        }
    }

    static func fromFilters(merchant: ReceiptHistoryChoice, month: ReceiptHistoryChoice,
                            filter: ReceiptBrowsingFilter, collection: String, includeArchived: Bool) -> Self? {
        // Preserve the filter meaning. Wallet rules use purchase fields, not archive, status, or total filters.
        guard collection == "All receipts", !includeArchived, !filter.hasAmount, filter.validation == nil else { return nil }
        let date: PurchaseDate?
        switch filter.dateMode {
        case .captured: return nil
        case .any: date = nil
        case .month:
            switch month {
            case .all: date = nil
            case .missing: date = .unknown
            case .value(let key): date = .month(key)
            }
        case .day: date = .day(ReceiptBrowsingFilter.key(filter.start))
        case .range:
            date = .range(start: ReceiptBrowsingFilter.key(filter.start), end: ReceiptBrowsingFilter.key(filter.end))
        }
        let rule = Self(merchants: merchant == .all ? [] : [merchant], tags: filter.tag.map { [$0] } ?? [], purchaseDate: date)
        return rule.isValid ? rule : nil
    }
}

struct ReceiptWalletRulePreview {
    let added: [ReceiptRecord]
    let removed: [ReceiptRecord]
    let total: Int

    init(records: [ReceiptRecord], current: ReceiptWalletCollection?, proposed: ReceiptWalletCollection) {
        let currentlyIncludes = current?.membership()
        let willInclude = proposed.membership()
        var added: [ReceiptRecord] = []
        var removed: [ReceiptRecord] = []
        var total = 0
        for record in records where !record.isArchived {
            let wasIncluded = currentlyIncludes?(record) ?? false
            let isIncluded = willInclude(record)
            if isIncluded {
                total += 1
                if !wasIncluded { added.append(record) }
            } else if wasIncluded {
                removed.append(record)
            }
        }
        self.added = added
        self.removed = removed
        self.total = total
    }
}
