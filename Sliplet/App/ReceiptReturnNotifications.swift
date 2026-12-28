import Foundation
import Observation
import UserNotifications

@MainActor @Observable
final class ReceiptReturnReminderRoute {
    var pending: UUID?
}

protocol ReceiptReturnNotificationScheduling: Sendable {
    func reconcile(_ reminders: [ReceiptReturnReminder], requestPermission: Bool) async -> Set<UUID>
    func cancel(token: UUID) async
}

struct ReceiptReturnNotifications: ReceiptReturnNotificationScheduling {
    private static let prefix = "sliplet.return-reminder."

    static func identifier(for token: UUID) -> String { prefix + token.uuidString }

    static func token(from identifier: String) -> UUID? {
        guard identifier.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(identifier.dropFirst(prefix.count)))
    }

    static func request(token: UUID, at date: Date, warranty: Bool = false) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = warranty ? "Warranty reminder" : "Return reminder"
        content.body = "Open Sliplet to view your receipt."
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: identifier(for: token), content: content, trigger: trigger)
    }

    func reconcile(_ reminders: [ReceiptReturnReminder], requestPermission: Bool) async -> Set<UUID> {
        let center = UNUserNotificationCenter.current()
        let active = reminders.filter { !$0.isHandled }
        let warranties = Set(active.lazy.filter { $0.isWarranty == true }.map(\.token))
        let known = Set(active.map(\.token))
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        let now = Date()
        var future: [UUID: Date] = [:]
        for reminder in active {
            if let date = reminder.notifyAt, date > now { future[reminder.token] = date }
        }

        let systemPending = Set(pending.compactMap { Self.token(from: $0.identifier) })
        center.removePendingNotificationRequests(withIdentifiers: systemPending
            .filter { future[$0] == nil }.map(Self.identifier(for:)))
        let obsoleteDelivered = delivered.compactMap { Self.token(from: $0.request.identifier) }
            .filter { !known.contains($0) }
        center.removeDeliveredNotifications(withIdentifiers: obsoleteDelivered.map(Self.identifier(for:)))
        guard !future.isEmpty else { return [] }

        var status = await center.notificationSettings().authorizationStatus
        if requestPermission, status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert])
            status = await center.notificationSettings().authorizationStatus
        }
        guard [.authorized, .provisional, .ephemeral].contains(status) else {
            center.removePendingNotificationRequests(withIdentifiers: systemPending.map(Self.identifier(for:)))
            return []
        }

        var scheduled = systemPending.intersection(Set(future.keys))
        for (token, date) in future where !scheduled.contains(token) && date > .now {
            do {
                try await center.add(Self.request(token: token, at: date, warranty: warranties.contains(token)))
                scheduled.insert(token)
            } catch {
                // The saved date still works even if iOS could not register a notification.
            }
        }
        return scheduled
    }

    func cancel(token: UUID) async {
        let center = UNUserNotificationCenter.current()
        let identifier = Self.identifier(for: token)
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }
}

#if DEBUG
struct FictionalReceiptReturnNotifications: ReceiptReturnNotificationScheduling {
    func reconcile(_ reminders: [ReceiptReturnReminder], requestPermission: Bool) async -> Set<UUID> { [] }
    func cancel(token: UUID) async {}
}
#endif
