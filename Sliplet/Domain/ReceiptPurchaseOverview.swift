import Foundation

/// An exact, memory-only index of the receipts that contribute to purchase totals.
struct ReceiptPurchaseOverview: Sendable {
    struct Entry: Sendable, Identifiable {
        let record: ReceiptRecord
        let isDuplicate: Bool
        var id: UUID { record.id }
    }

    struct Summary: Sendable {
        private(set) var entries: [Entry] = []
        private(set) var copies: [Entry] = []
        private(set) var count = 0
        private(set) var net = Decimal.zero
        private var scale: UInt8 = 0

        mutating func add(_ entry: Entry, amount: Decimal, minorUnitScale: UInt8) {
            if entry.isDuplicate {
                copies.append(entry)
                return
            }
            entries.append(entry)
            count += 1
            scale = max(scale, minorUnitScale)
            net += amount
        }

        func amount(currency: String) -> String {
            net.formatted(.currency(code: currency).presentation(.isoCode)
                .precision(.fractionLength(Int(scale))))
        }
    }

    struct Currency: Sendable {
        var all = Summary()
        var merchants: [String: Summary] = [:]
        // A refund-only merchant can push another merchant's share above 100%.
        // In that case keep the signed amounts, without a part-to-whole chart.
        var merchantShares: [String: Double] {
            guard all.net > 0, merchants.values.allSatisfy({ $0.net >= 0 }) else { return [:] }
            return merchants.mapValues { NSDecimalNumber(decimal: $0.net / all.net).doubleValue }
        }

        var merchantsBySpending: [String] {
            merchants.keys.sorted { lhs, rhs in
                let a = merchants[lhs]?.net ?? 0
                let b = merchants[rhs]?.net ?? 0
                return a == b ? lhs < rhs : a > b
            }
        }
    }

    struct Month: Sendable {
        var currencies: [String: Currency] = [:]
        var needsReview: [Entry] = []
    }

    private struct CopyKey: Hashable {
        let image: Data
        let merchant: String
        let date: ReceiptDateKey
        let currency: String
        let amount: Decimal

        init(_ record: ReceiptRecord, merchant: String, date: ReceiptDate, printed: ReceiptMoney) {
            image = record.asset.sha256
            self.merchant = merchant
            self.date = ReceiptDateKey(date)
            currency = printed.currency.code
            amount = Decimal(printed.minorUnits) / pow(Decimal(10), Int(printed.currency.minorUnitScale))
        }
    }

    private struct ReceiptDateKey: Hashable {
        let year: Int
        let month: Int
        let day: Int

        init(_ date: ReceiptDate) {
            year = date.year
            month = date.month
            day = date.day
        }
    }

    /// An aggregate snapshot. No receipt records, pictures or merchant names reach the renderer.
    struct Year: Identifiable, Sendable, Equatable {
        let id: Int
        let counts: [Int]
        let merchantCount: Int
        let total: Int
        let peak: Int

        init(id: Int, counts: [Int], merchantCount: Int) {
            precondition(counts.count == 12)
            self.id = id
            self.counts = counts
            self.merchantCount = merchantCount
            total = counts.reduce(0, +)
            peak = counts.max() ?? 0
        }

        // A divider is always present. Bound the cost independently of wallet size.
        func layers(_ month: Int) -> Int {
            1 + min(8, Int(Double(counts[month]).squareRoot().rounded(.up)))
        }

        func landingMonth(today: Date = .now) -> Int {
            let calendar = Calendar(identifier: .gregorian)
            if calendar.component(.year, from: today) == id {
                return calendar.component(.month, from: today) - 1
            }
            return counts.lastIndex(where: { $0 > 0 }) ?? 0
        }
    }

    private struct AnnualCounts {
        var counts = Array(repeating: 0, count: 12)
        var merchants = Set<String>()
    }

    let years: [Year]
    let months: [String: Month]
    let monthKeys: [String]
    let undated: [Entry]

    init(records: [ReceiptRecord]) {
        var annual: [Int: AnnualCounts] = [:]
        var months: [String: Month] = [:]
        var undated: [Entry] = []
        var seen: Set<CopyKey> = []
        // An exact duplicate of a confirmed refund must not win over its confirmed copy.
        let confirmedRefunds = Set(records.compactMap { record -> CopyKey? in
            let fields = record.current.fields
            guard record.positiveRefundConfirmed == true, let printed = fields.total, printed.minorUnits > 0,
                  let merchant = fields.merchant, let date = fields.purchaseDate,
                  fields.currency == printed.currency, ReceiptCompletion.isComplete(record) else { return nil }
            return CopyKey(record, merchant: merchant, date: date, printed: printed)
        })
        for record in records.sorted(by: ReceiptHistory.newestFirst) {
            guard !Task.isCancelled else { break }
            guard let key = ReceiptHistory.monthKey(record), let date = record.current.fields.purchaseDate else {
                undated.append(Entry(record: record, isDuplicate: false))
                continue
            }
            let fields = record.current.fields
            guard record.current.review.isFinished, let merchant = fields.merchant, let printed = fields.total,
                  let total = record.purchaseOverviewTotal, fields.currency == total.currency,
                  ReceiptCompletion.isComplete(record) else {
                months[key, default: Month()].needsReview.append(Entry(record: record, isDuplicate: false))
                continue
            }
            let signedAmount = Decimal(total.minorUnits) / pow(Decimal(10), Int(total.currency.minorUnitScale))
            let copy = CopyKey(record, merchant: merchant, date: date, printed: printed)
            let supersededByRefund = total.minorUnits > 0 && confirmedRefunds.contains(copy)
            let entry = Entry(record: record, isDuplicate: supersededByRefund || !seen.insert(copy).inserted)
            if !entry.isDuplicate {
                annual[date.year, default: AnnualCounts()].counts[date.month - 1] += 1
                annual[date.year, default: AnnualCounts()].merchants.insert(merchant)
            }
            let currency = total.currency.code
            months[key, default: Month()].currencies[currency, default: Currency()].all.add(
                entry, amount: signedAmount, minorUnitScale: total.currency.minorUnitScale)
            months[key, default: Month()].currencies[currency, default: Currency()].merchants[merchant, default: Summary()].add(
                entry, amount: signedAmount, minorUnitScale: total.currency.minorUnitScale)
        }
        years = annual.map { Year(id: $0.key, counts: $0.value.counts, merchantCount: $0.value.merchants.count) }
            .sorted { $0.id > $1.id }
        self.months = months
        self.monthKeys = months.keys.sorted(by: >)
        self.undated = undated
    }
}
