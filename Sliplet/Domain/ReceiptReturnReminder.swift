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
