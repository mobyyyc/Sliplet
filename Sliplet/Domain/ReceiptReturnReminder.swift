import Foundation

struct ReceiptReturnReminder: Codable, Equatable, Sendable {
    let token: UUID
    let returnBy: ReceiptDate
    let notifyAt: Date?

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
    struct Entry: Identifiable {
        let receipt: ReceiptRecord
        let returnBy: ReceiptDate
        var id: UUID { receipt.id }
    }

    private(set) var upcoming: [Entry] = []
    private(set) var past: [Entry] = []

    init(receipts: [ReceiptRecord], reminders: [UUID: ReceiptReturnReminder], today: ReceiptDate) {
        guard !reminders.isEmpty else { return }

        func order(_ date: ReceiptDate) -> Int { date.year * 10_000 + date.month * 100 + date.day }
        let todayOrder = order(today)
        for receipt in receipts {
            guard let reminder = reminders[receipt.id] else { continue }
            let entry = Entry(receipt: receipt, returnBy: reminder.returnBy)
            if order(entry.returnBy) >= todayOrder { upcoming.append(entry) }
            else { past.append(entry) }
        }
        // Keep the wallet's purchase order when two receipts are due on the same day.
        upcoming.sort { order($0.returnBy) < order($1.returnBy) }
        past.sort { order($0.returnBy) > order($1.returnBy) }
    }
}
