import Foundation

struct ReceiptReturnReminder: Codable, Equatable, Sendable {
    let token: UUID
    let returnBy: ReceiptDate
    var notifyAt: Date?
    var isWarranty: Bool? = nil
    var handledAt: Date? = nil
    var isHandled: Bool { handledAt != nil }

    static func notificationDate(for deadline: ReceiptDate, now: Date = .now,
                                 calendar: Calendar = .current) -> Date? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        guard let onDeadline = gregorian.date(from: DateComponents(
            year: deadline.year, month: deadline.month, day: deadline.day, hour: 9)) else { return nil }
        // Last-minute setup still leaves the same morning available if it is in the future.
        let earlier = gregorian.date(byAdding: .day, value: -1, to: onDeadline)
        return [earlier, onDeadline].compactMap { $0 }.first { $0 > now }
    }
}

struct ReceiptReturnDeadlines {
    enum RefundStatus: Equatable {
        case recorded(ReceiptMoney)
        case needsReview
    }

    struct Entry: Identifiable {
        let receipt: ReceiptRecord
        let returnBy: ReceiptDate
        let handledAt: Date?
        let refundStatus: RefundStatus?
        var id: UUID { receipt.id }
    }

    private(set) var upcoming: [Entry] = []
    private(set) var past: [Entry] = []
    private(set) var handled: [Entry] = []

    init(receipts: [ReceiptRecord], reminders: [UUID: ReceiptReturnReminder], today: ReceiptDate) {
        guard !reminders.isEmpty else { return }

        var refundsByPurchase: [UUID: [ReceiptRecord]] = [:]
        for refund in receipts {
            if let link = refund.refundLink, reminders[link.purchaseID] != nil {
                refundsByPurchase[link.purchaseID, default: []].append(refund)
            }
        }

        func order(_ date: ReceiptDate) -> Int { date.year * 10_000 + date.month * 100 + date.day }
        let todayOrder = order(today)
        for receipt in receipts {
            guard let reminder = reminders[receipt.id] else { continue }
            let refunds = (refundsByPurchase[receipt.id] ?? []).filter { $0.refundLink?.matches(receipt) == true }
            let status: RefundStatus? = if refunds.isEmpty {
                nil
            } else if let amount = ReceiptRefundLink.totalRefunded(refunds, for: receipt) {
                .recorded(amount)
            } else {
                .needsReview
            }
            let entry = Entry(receipt: receipt, returnBy: reminder.returnBy, handledAt: reminder.handledAt, refundStatus: status)
            if reminder.isHandled { handled.append(entry) }
            else if order(entry.returnBy) >= todayOrder { upcoming.append(entry) }
            else { past.append(entry) }
        }
        // Keep the wallet's purchase order when two receipts are due on the same day.
        upcoming.sort { order($0.returnBy) < order($1.returnBy) }
        past.sort { order($0.returnBy) > order($1.returnBy) }
        handled.sort { ($0.handledAt ?? .distantPast) > ($1.handledAt ?? .distantPast) }
    }
}
