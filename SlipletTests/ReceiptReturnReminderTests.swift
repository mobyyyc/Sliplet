import XCTest
import UserNotifications
@testable import Sliplet

@MainActor final class ReceiptReturnReminderTests: XCTestCase {
    private struct Key: ReceiptStoreKeyProvider {
        func loadKey() -> Data? { Data(repeating: 0x73, count: 32) }
        func createKey() -> Data { Data(repeating: 0x73, count: 32) }
    }

    private actor Notifications: ReceiptReturnNotificationScheduling {
        let allowsNotifications: Bool
        private(set) var reminders: [ReceiptReturnReminder] = []
        private(set) var prompts = 0
        private(set) var pending: Set<UUID> = []
        private(set) var cancelled: [UUID] = []

        init(allowsNotifications: Bool = false) { self.allowsNotifications = allowsNotifications }

        func reconcile(_ reminders: [ReceiptReturnReminder], requestPermission: Bool) async -> Set<UUID> {
            self.reminders = reminders
            if requestPermission { prompts += 1 }
            pending = allowsNotifications ? Set(reminders.compactMap { reminder in
                guard !reminder.isHandled, let date = reminder.notifyAt, date > .now else { return nil }
                return reminder.token
            }) : []
            return pending
        }

        func cancel(token: UUID) async {
            cancelled.append(token)
            pending.remove(token)
        }
    }

    func testReminderUsesConfirmedCivilDayAndAvailableMorning() throws {
        let day = try ReceiptDate(year: 2026, month: 11, day: 2)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Toronto"))
        func date(_ day: Int, hour: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour)))
        }
        XCTAssertEqual(ReceiptReturnReminder.notificationDate(for: day, now: try date(1, hour: 8), calendar: calendar),
                       try date(1, hour: 9))
        XCTAssertEqual(ReceiptReturnReminder.notificationDate(for: day, now: try date(1, hour: 16), calendar: calendar),
                       try date(2, hour: 9))
        XCTAssertNil(ReceiptReturnReminder.notificationDate(for: day, now: try date(2, hour: 10), calendar: calendar))
    }

    func testDeadlinesIncludeTodayAndSortAcrossMonths() throws {
        let soon = SplitFixture.record(amounts: [100])
        let today = SplitFixture.record(amounts: [100])
        let lastMonth = SplitFixture.record(amounts: [100])
        let yesterday = SplitFixture.record(amounts: [100])
        let undated = SplitFixture.record(amounts: [100])
        let tomorrow = SplitFixture.record(amounts: [100])
        let handled = SplitFixture.record(amounts: [100])
        func reminder(_ month: Int, _ day: Int) throws -> ReceiptReturnReminder {
            try .init(token: UUID(), returnBy: .init(year: 2026, month: month, day: day), notifyAt: nil)
        }
        let deadlines = try ReceiptReturnDeadlines(
            receipts: [soon, today, lastMonth, undated, yesterday, tomorrow, handled],
            reminders: [
                soon.id: reminder(12, 15), today.id: reminder(12, 9), lastMonth.id: reminder(11, 30),
                yesterday.id: reminder(12, 8), tomorrow.id: reminder(12, 10), UUID(): reminder(12, 9),
                handled.id: .init(token: UUID(), returnBy: .init(year: 2026, month: 12, day: 10),
                                  notifyAt: nil, handledAt: Date(timeIntervalSince1970: 1_798_236_000))
            ],
            today: .init(year: 2026, month: 12, day: 9)
        )
        XCTAssertEqual(deadlines.upcoming.map(\.id), [today.id, tomorrow.id, soon.id])
        XCTAssertEqual(deadlines.past.map(\.id), [yesterday.id, lastMonth.id])
        XCTAssertEqual(deadlines.handled.map(\.id), [handled.id])
    }

    func testDeadlineRefundStatusUsesVerifiedAmountsAndKeepsDeadlineGrouping() throws {
        func record(_ amount: Int64, image: UInt8) -> ReceiptRecord {
            let fixture = SplitFixture.record(amounts: [amount])
            return ReceiptRecord(id: fixture.id, createdAt: fixture.createdAt, updatedAt: fixture.updatedAt,
                original: fixture.original, asset: .init(id: fixture.asset.id, mediaType: "image/png",
                    byteCount: 1, sha256: Data(repeating: image, count: 32)), revisions: fixture.revisions)
        }
        let partial = record(2_000, image: 1)
        let awaiting = record(1_000, image: 2)
        let needsReview = record(2_500, image: 3)
        var negative = record(-350, image: 4)
        negative.refundLink = .init(purchase: partial)
        var positive = record(575, image: 5)
        positive.refundLink = .init(purchase: partial)
        positive.positiveRefundConfirmed = true
        var unconfirmed = record(700, image: 6)
        unconfirmed.refundLink = .init(purchase: needsReview)
        let today = try ReceiptDate(year: 2026, month: 12, day: 11)
        let later = try ReceiptDate(year: 2026, month: 12, day: 15)
        let past = try ReceiptDate(year: 2026, month: 12, day: 9)
        let reminders = [
            partial.id: ReceiptReturnReminder(token: UUID(), returnBy: today, notifyAt: nil),
            awaiting.id: ReceiptReturnReminder(token: UUID(), returnBy: later, notifyAt: nil),
            needsReview.id: ReceiptReturnReminder(token: UUID(), returnBy: past, notifyAt: nil)
        ]

        let result = ReceiptReturnDeadlines(receipts: [partial, awaiting, needsReview, negative, positive, unconfirmed],
                                            reminders: reminders, today: today)
        XCTAssertEqual(result.upcoming.map(\.id), [partial.id, awaiting.id])
        XCTAssertEqual(result.upcoming.map(\.refundStatus), [.recorded(.init(minorUnits: 925, currency: .cad)), nil])
        XCTAssertEqual(result.past.map(\.id), [needsReview.id])
        XCTAssertEqual(result.past.map(\.refundStatus), [.needsReview])
    }

    func testSystemNotificationUsesAnOpaqueTokenAndGenericCopy() throws {
        let token = UUID()
        let date = Date(timeIntervalSince1970: 1_900_123_456)
        let request = ReceiptReturnNotifications.request(token: token, at: date)
        XCTAssertEqual(ReceiptReturnNotifications.token(from: request.identifier), token)
        XCTAssertNil(ReceiptReturnNotifications.token(from: token.uuidString))
        XCTAssertEqual(request.content.title, "Return reminder")
        let warranty = ReceiptReturnNotifications.request(token: token, at: date, warranty: true)
        XCTAssertEqual(warranty.content.title, "Warranty reminder")
        XCTAssertEqual(warranty.content.body, request.content.body)
        XCTAssertTrue(warranty.content.userInfo.isEmpty)
        XCTAssertEqual(request.content.body, "Open Sliplet to view your receipt.")
        XCTAssertTrue(request.content.userInfo.isEmpty)
        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertFalse(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.date, date)
    }

    func testWarrantyWithoutPermissionAndLockedRoute() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let fixture = SplitFixture.record(amounts: [1234], adjustments: [])
        let saved = try await store.create(extraction: fixture.original, originalImage: SyntheticFixture.imageData(),
                                           mediaType: "image/png", correction: fixture.current.fields, review: .sourceReviewed)
        try await store.close()
        let scheduler = Notifications()
        let workspace = ReceiptWorkspace(directory: url, keyProvider: Key(), returnNotifications: scheduler)
        workspace.activate(protectedDataAvailable: true)
        try await wait { workspace.availability == .ready }
        let day = try ReceiptDate(year: 2031, month: 3, day: 5)
        let alert = ReceiptReturnReminder(token: UUID(), returnBy: day, notifyAt: .now.addingTimeInterval(3600), isWarranty: true)
        let care = ReceiptItemCare(lineID: saved.current.fields.items[0].id, warranty: alert)
        let scheduled = try await workspace.saveItemCare(saved, value: care)
        XCTAssertFalse(scheduled)
        workspace.privacyCovered = true
        workspace.openReturnReminder(alert.token)
        XCTAssertNil(workspace.selected)
        workspace.privacyCovered = false
        workspace.openReturnReminder(alert.token)
        try await wait { workspace.image != nil }
        XCTAssertEqual(workspace.selected?.care(for: care.lineID), care)
        workspace.suspend()
    }

    func testDateSurvivesNotificationDenialAndRouteWaitsForAccess() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let fixture = SplitFixture.record(amounts: [1234], adjustments: [])
        let saved = try await store.create(extraction: fixture.original, originalImage: SyntheticFixture.imageData(),
                                           mediaType: "image/png", correction: fixture.current.fields, review: .sourceReviewed)
        try await store.close()
        let scheduler = Notifications()
        let workspace = ReceiptWorkspace(directory: url, keyProvider: Key(), returnNotifications: scheduler)
        workspace.activate(protectedDataAvailable: true)
        try await wait { workspace.availability == .ready }
        workspace.open(saved)
        try await wait { workspace.image != nil }
        let deadline = try ReceiptDate(year: 2030, month: 3, day: 5)
        let original = ReceiptReturnReminder(token: UUID(), returnBy: deadline, notifyAt: .now.addingTimeInterval(3_600))
        let scheduled = try await workspace.saveReturnReminder(original, receiptID: saved.id)
        XCTAssertFalse(scheduled)
        XCTAssertEqual(workspace.returnReminders?[saved.id], original)
        XCTAssertEqual(workspace.selected, saved)
        let prompts = await scheduler.prompts
        XCTAssertEqual(prompts, 1)

        workspace.suspend()
        XCTAssertNil(workspace.returnReminders)
        workspace.openReturnReminder(original.token)
        XCTAssertNil(workspace.selected)
        workspace.activate(protectedDataAvailable: true)
        try await wait { workspace.availability == .ready }
        XCTAssertEqual(workspace.returnReminders?[saved.id], original)
        workspace.privacyCovered = true
        workspace.openReturnReminder(original.token)
        XCTAssertNil(workspace.selected)
        workspace.privacyCovered = false
        workspace.openReturnReminder(original.token)
        try await wait { workspace.image != nil }
        XCTAssertEqual(workspace.selected, saved)

        workspace.backToWallet()
        let revisedDeadline = try ReceiptDate(year: 2030, month: 3, day: 7)
        let edited = ReceiptReturnReminder(token: UUID(), returnBy: revisedDeadline, notifyAt: nil)
        _ = try await workspace.saveReturnReminder(edited, receiptID: saved.id)
        XCTAssertEqual(workspace.returnReminders?[saved.id], edited)
        workspace.openReturnReminder(original.token)
        XCTAssertNil(workspace.selected)
        workspace.openReturnReminder(edited.token)
        try await wait { workspace.image != nil }
        workspace.deleteReceipt(saved)
        try await wait { workspace.receipts.isEmpty && !workspace.saving }
        XCTAssertTrue(workspace.returnReminders?.isEmpty == true)
        workspace.suspend()
        workspace.activate(protectedDataAvailable: true)
        try await wait { workspace.availability == .ready }
        XCTAssertTrue(workspace.returnReminders?.isEmpty == true)
        try await waitForEmptyNotifications(scheduler)
        workspace.suspend()
    }

    func testHandlingCancelsOnlyThatNotificationAndPersistsUntilReopened() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let fixture = SplitFixture.record(amounts: [1234])
        let image = try SyntheticFixture.imageData()
        let first = try await store.create(extraction: fixture.original, originalImage: image,
                                           mediaType: "image/png", correction: fixture.current.fields, review: .sourceReviewed)
        let other = try await store.create(extraction: fixture.original, originalImage: image,
                                           mediaType: "image/png", correction: fixture.current.fields, review: .sourceReviewed)
        try await store.close()
        let scheduler = Notifications(allowsNotifications: true)
        let workspace = ReceiptWorkspace(directory: url, keyProvider: Key(), returnNotifications: scheduler)
        workspace.activate(protectedDataAvailable: true)
        try await wait { workspace.availability == .ready }
        let deadline = try ReceiptDate(year: 2030, month: 3, day: 5)
        let firstReminder = ReceiptReturnReminder(token: UUID(), returnBy: deadline, notifyAt: .now.addingTimeInterval(3_600))
        let otherReminder = ReceiptReturnReminder(token: UUID(), returnBy: deadline, notifyAt: .now.addingTimeInterval(7_200))
        workspace.open(first)
        try await wait { workspace.image != nil }
        _ = try await workspace.saveReturnReminder(firstReminder, receiptID: first.id)
        workspace.open(other)
        try await wait { workspace.selected?.id == other.id && workspace.image != nil }
        _ = try await workspace.saveReturnReminder(otherReminder, receiptID: other.id)
        XCTAssertEqual(workspace.scheduledReturnReminders, [firstReminder.token, otherReminder.token])
        workspace.backToWallet()

        try await workspace.setReturnHandled(true, receiptID: first.id)
        let completed = try XCTUnwrap(workspace.returnReminders?[first.id])
        XCTAssertTrue(completed.isHandled)
        XCTAssertEqual(completed.returnBy, deadline)
        XCTAssertNil(completed.notifyAt)
        XCTAssertEqual(workspace.scheduledReturnReminders, [otherReminder.token])
        let cancelled = await scheduler.cancelled
        let pending = await scheduler.pending
        XCTAssertEqual(cancelled, [firstReminder.token])
        XCTAssertEqual(pending, [otherReminder.token])
        XCTAssertEqual(workspace.returnReminders?[other.id], otherReminder)

        workspace.suspend()
        workspace.activate(protectedDataAvailable: true)
        try await wait { workspace.availability == .ready }
        XCTAssertEqual(workspace.returnReminders?[first.id], completed)
        XCTAssertEqual(workspace.receipts.first(where: { $0.id == first.id }), first)
        workspace.openReturnReminder(firstReminder.token)
        workspace.openReturnReminder(completed.token)
        XCTAssertNil(workspace.selected)

        try await workspace.setReturnHandled(false, receiptID: first.id)
        let reopened = try XCTUnwrap(workspace.returnReminders?[first.id])
        XCTAssertFalse(reopened.isHandled)
        XCTAssertEqual(reopened.returnBy, deadline)
        XCTAssertNil(reopened.notifyAt)
        XCTAssertNotEqual(reopened.token, firstReminder.token)
        XCTAssertEqual(workspace.scheduledReturnReminders, [otherReminder.token])
        workspace.suspend()
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Workspace did not reach the expected state")
    }

    private func waitForEmptyNotifications(_ scheduler: Notifications) async throws {
        for _ in 0..<200 {
            if await scheduler.reminders.isEmpty { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("The removed reminder remained in the scheduler")
    }
}
