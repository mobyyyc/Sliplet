import Foundation

/// A read-only selection of saved rows. No OCR, model request or link writes.
struct PurchaseOrganizationPreview: Sendable {
    enum Period: String, CaseIterable, Sendable {
        case week = "Last 7 days", month = "Past month", halfYear = "Past 6 months"
    }

    struct Window: Equatable, Sendable {
        let start: Date
        let end: Date
        private let firstDay: Int
        private let lastDay: Int

        init(_ period: Period, now: Date, timeZone: TimeZone = .current) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            end = calendar.startOfDay(for: now)
            // Open lower boundary, closed upper boundary, in local calendar days.
            let lower = period == .week
                ? calendar.date(byAdding: .day, value: -7, to: end)!
                : calendar.date(byAdding: .month, value: period == .month ? -1 : -6, to: end)!
            start = calendar.date(byAdding: .day, value: 1, to: lower)!
            func key(_ day: Date) -> Int {
                let c = calendar.dateComponents([.year, .month, .day], from: day)
                return c.year! * 10000 + c.month! * 100 + c.day!
            }
            firstDay = key(start)
            lastDay = key(end)
        }

        func contains(_ date: ReceiptDate) -> Bool {
            (firstDay...lastDay).contains(date.year * 10000 + date.month * 100 + date.day)
        }
    }

    private(set) var undated = 0
    private(set) var selectedReceipts = 0
    private(set) var eligibleReceipts = 0
    private(set) var undatedEligible = 0
    private(set) var drafts = 0
    private(set) var refunds = 0
    private(set) var duplicates = 0
    private(set) var missingEvidence = 0
    private(set) var nonPurchases = 0
    private(set) var lines: [PurchaseEvidence] = []

    init(records: [ReceiptRecord], window: Window, includeUndated: Bool) {
        var seen = Set<UUID>()
        var selected: [ReceiptRecord] = []
        var copies: [Data: Int] = [:]
        for record in records where seen.insert(record.id).inserted {
            if Task.isCancelled { return }
            if let date = record.current.fields.purchaseDate {
                guard window.contains(date) else { continue }
            } else {
                undated += 1
                guard includeUndated else { continue }
            }
            selected.append(record)
            copies[record.asset.sha256, default: 0] += 1
        }
        selectedReceipts = selected.count
        for record in selected {
            if Task.isCancelled { return }
            let fields = record.current.fields
            // Set aside all copies rather than picking a potentially conflicting revision.
            if copies[record.asset.sha256, default: 0] > 1 {
                duplicates += 1
                continue
            }
            if record.refundLink != nil || record.positiveRefundConfirmed == true || (fields.total?.minorUnits ?? 0) < 0 {
                refunds += 1
                continue
            }
            if fields.purchaseDate == nil {
                // An explicitly included date-only draft stays undated and unfinalized.
                var draft = ReceiptReviewDraft(fields: fields)
                draft.subtotalNotPrinted = fields.subtotal == nil
                guard draft.reconciliation.fixes.map(\.target) == [.date] else {
                    drafts += 1
                    continue
                }
            } else if !ReceiptCompletion.isComplete(record) {
                drafts += 1
                continue
            }
            let sources = Set(record.original.rawOCR.map(\.id))
            let before = lines.count
            for item in fields.items {
                guard (fields.total?.minorUnits ?? 0) > 0, (item.amount?.minorUnits ?? 0) > 0 else {
                    nonPurchases += 1
                    continue
                }
                guard !item.sourceLineIDs.isEmpty, item.sourceLineIDs.allSatisfy(sources.contains) else {
                    missingEvidence += 1
                    continue
                }
                lines.append(PurchaseEvidence(record: record, lineID: item.id))
            }
            if lines.count > before {
                eligibleReceipts += 1
                if fields.purchaseDate == nil { undatedEligible += 1 }
            }
        }
    }
}
