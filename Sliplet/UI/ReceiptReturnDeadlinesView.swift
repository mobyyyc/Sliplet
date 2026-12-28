import SwiftUI

struct ReceiptReturnDeadlinesView: View {
    let workspace: ReceiptWorkspace
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = ReceiptBrowsingPeriod.today()
    @State private var showsPast = false
    @State private var showsHandled = false
    @State private var pendingEntry: ReceiptReturnDeadlines.Entry?
    @State private var error: String?

    private var pendingAction: ReceiptReturnHandlingAction { .init(isHandled: pendingEntry?.handledAt != nil) }

    var body: some View {
        let items = ReceiptItemDeadline.upcoming(workspace.orderedReceipts, today: today)
        Group {
            if !workspace.active || workspace.privacyCovered {
                ReceiptLockScreen()
            } else if let reminders = workspace.returnReminders {
                let deadlines = ReceiptReturnDeadlines(receipts: workspace.orderedReceipts, reminders: reminders, today: today)
                if items.isEmpty && deadlines.upcoming.isEmpty && deadlines.past.isEmpty && deadlines.handled.isEmpty {
                    ContentUnavailableView("No return deadlines yet", systemImage: "calendar.badge.clock",
                                           description: Text("Set a return reminder in a receipt’s options."))
                } else {
                    list(deadlines, items)
                }
            } else {
                ContentUnavailableView("Return deadlines unavailable", systemImage: "calendar.badge.exclamationmark")
            }
        }
        .navigationTitle(items.isEmpty ? "Return deadlines" : "Deadlines")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { today = ReceiptBrowsingPeriod.today() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            today = ReceiptBrowsingPeriod.today()
        }
        .confirmationDialog(pendingAction.confirmationTitle, isPresented: Binding(get: { pendingEntry != nil }, set: {
            if !$0 { pendingEntry = nil }
        }), titleVisibility: .visible, presenting: pendingEntry) { entry in
            let action = ReceiptReturnHandlingAction(isHandled: entry.handledAt != nil)
            Button(action.title) { changeHandling(entry, action) }.accessibilityIdentifier("confirmReturnHandled")
        } message: { entry in
            Text(ReceiptReturnHandlingAction(isHandled: entry.handledAt != nil).confirmationMessage)
        }
        .alert("Couldn’t update return", isPresented: Binding(get: { error != nil }, set: {
            if !$0 { error = nil }
        })) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
    }

    private func list(_ deadlines: ReceiptReturnDeadlines, _ items: [ReceiptItemDeadline]) -> some View {
        List {
            if !items.isEmpty {
                Section("Upcoming items") {
                    ForEach(items) { row in
                        NavigationLink {
                            ReceiptItemCareView(workspace: workspace, receipt: row.receipt, item: row.item)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.item.paperName)
                                if let merchant = row.receipt.current.fields.merchant { Text(merchant).font(.subheadline) }
                                Text(row.title + " · " + PurchasePresentation.date(row.reminder.returnBy))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }.accessibilityIdentifier("itemDeadline")
                    }
                }
            }
            if !deadlines.upcoming.isEmpty || items.isEmpty {
                Section("Upcoming") {
                    if deadlines.upcoming.isEmpty {
                        Text("No upcoming deadlines").foregroundStyle(.secondary)
                    }
                    ForEach(deadlines.upcoming, content: link)
                }
            }
            if !deadlines.past.isEmpty {
                Section {
                    DisclosureGroup("Past deadlines", isExpanded: $showsPast) {
                        ForEach(deadlines.past, content: link)
                    }
                }
            }
            if !deadlines.handled.isEmpty {
                Section {
                    DisclosureGroup("Handled", isExpanded: $showsHandled) {
                        ForEach(deadlines.handled, content: link)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .disabled(workspace.saving)
    }

    private func link(_ entry: ReceiptReturnDeadlines.Entry) -> some View {
        NavigationLink {
            ReturnDeadlineReceiptView(workspace: workspace, receiptID: entry.id)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        receiptTitle(entry.receipt)
                        Spacer(minLength: 0)
                        deadline(entry).fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        receiptTitle(entry.receipt)
                        deadline(entry)
                    }
                }
                if let status = entry.refundStatus {
                    refundLabel(status)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("returnDeadlineReceipt-\(entry.id)")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            let action = ReceiptReturnHandlingAction(isHandled: entry.handledAt != nil)
            Button(action.title, systemImage: action.symbol) { pendingEntry = entry }
                .tint(.gray)
                .accessibilityIdentifier("changeReturnHandled")
        }
    }

    private func receiptTitle(_ receipt: ReceiptRecord) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(receipt.current.fields.merchant ?? "Receipt").font(.body.weight(.medium))
            if let purchased = receipt.current.fields.purchaseDate {
                Text(dateLabel(purchased)).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func refundLabel(_ status: ReceiptReturnDeadlines.RefundStatus) -> some View {
        switch status {
        case .recorded(let amount):
            Label("Refund recorded · \(PurchasePresentation.price(amount))", systemImage: "arrow.uturn.backward")
        case .needsReview:
            Label("Check linked refunds", systemImage: "exclamationmark.circle")
        }
    }

    private func deadline(_ entry: ReceiptReturnDeadlines.Entry) -> some View {
        let date = entry.returnBy
        let due = date == today ? "Today" : dateLabel(date)
        let handled = entry.handledAt != nil
        let urgent = !handled && date == today
        return Text(handled ? "Handled" : due)
            .font(.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(urgent ? Color(uiColor: .systemBackground) : Color.primary)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(urgent ? Color.primary : Color.primary.opacity(0.065), in: .capsule)
            .accessibilityLabel(handled ? "Handled" : "Return by \(due)")
    }

    private func changeHandling(_ entry: ReceiptReturnDeadlines.Entry, _ action: ReceiptReturnHandlingAction) {
        Task {
            do {
                let handled = action == .markHandled
                try await workspace.setReturnHandled(handled, receiptID: entry.id)
                if handled { showsHandled = true }
            } catch is CancellationError {}
            catch let failure { error = ReceiptWorkspace.storageMessage(failure) }
        }
    }

    private func dateLabel(_ date: ReceiptDate) -> String {
        let text = ExactInput.dateText(date)
        return ReceiptDateSelection.date(text)?.formatted(date: .abbreviated, time: .omitted) ?? text
    }
}

private struct ReturnDeadlineReceiptView: View {
    let workspace: ReceiptWorkspace
    let receiptID: UUID
    @State private var editing = false
    @State private var showingRefunds = false

    var body: some View {
        PurchaseReceiptView(workspace: workspace, receiptID: receiptID)
            .toolbar {
                if workspace.active && !workspace.privacyCovered, let reminder = workspace.returnReminders?[receiptID] {
                    ToolbarItem(placement: .bottomBar) {
                        Button(reminder.isHandled ? "Return details" : "Edit return reminder",
                               systemImage: "calendar") { editing = true }
                            .accessibilityIdentifier("editReturnDeadline")
                    }
                }
                if workspace.active && !workspace.privacyCovered,
                   let purchase = workspace.receipts.first(where: { $0.id == receiptID }),
                   !workspace.linkedRefunds(for: purchase).isEmpty {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Refunds", systemImage: "arrow.uturn.backward") { showingRefunds = true }
                            .accessibilityIdentifier("viewReturnRefunds")
                    }
                }
            }
            .sheet(isPresented: $editing) {
                ReceiptReturnReminderView(workspace: workspace, receiptID: receiptID)
            }
            .sheet(isPresented: $showingRefunds) {
                ReceiptRefundsView(workspace: workspace, receiptID: receiptID, allowsEditing: false)
            }
    }
}
