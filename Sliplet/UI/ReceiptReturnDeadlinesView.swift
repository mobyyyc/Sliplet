import SwiftUI

struct ReceiptReturnDeadlinesView: View {
    let workspace: ReceiptWorkspace
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = ReceiptBrowsingPeriod.today()
    @State private var showsPast = false

    var body: some View {
        Group {
            if !workspace.active || workspace.privacyCovered {
                ReceiptLockScreen()
            } else if let reminders = workspace.returnReminders {
                let deadlines = ReceiptReturnDeadlines(receipts: workspace.orderedReceipts, reminders: reminders, today: today)
                if deadlines.upcoming.isEmpty && deadlines.past.isEmpty {
                    ContentUnavailableView("No return deadlines yet", systemImage: "calendar.badge.clock",
                                           description: Text("Set a return reminder in a receipt’s options."))
                } else {
                    list(deadlines)
                }
            } else {
                ContentUnavailableView("Return deadlines unavailable", systemImage: "calendar.badge.exclamationmark")
            }
        }
        .navigationTitle("Return deadlines")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { today = ReceiptBrowsingPeriod.today() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            today = ReceiptBrowsingPeriod.today()
        }
    }

    private func list(_ deadlines: ReceiptReturnDeadlines) -> some View {
        List {
            Section("Upcoming") {
                if deadlines.upcoming.isEmpty {
                    Text("No upcoming deadlines").foregroundStyle(.secondary)
                }
                ForEach(deadlines.upcoming, content: link)
            }
            if !deadlines.past.isEmpty {
                Section {
                    DisclosureGroup("Past deadlines", isExpanded: $showsPast) {
                        ForEach(deadlines.past, content: link)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    private func link(_ entry: ReceiptReturnDeadlines.Entry) -> some View {
        NavigationLink {
            ReturnDeadlineReceiptView(workspace: workspace, receiptID: entry.id)
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    receiptTitle(entry.receipt)
                    Spacer(minLength: 0)
                    deadline(entry.returnBy).fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 4) {
                    receiptTitle(entry.receipt)
                    deadline(entry.returnBy)
                }
            }
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("returnDeadlineReceipt-\(entry.id)")
    }

    private func receiptTitle(_ receipt: ReceiptRecord) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(receipt.current.fields.merchant ?? "Receipt").font(.body.weight(.medium))
            if let purchased = receipt.current.fields.purchaseDate {
                Text(dateLabel(purchased)).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func deadline(_ date: ReceiptDate) -> some View {
        Text(date == today ? "Today" : dateLabel(date))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(date == today ? .primary : .secondary)
            .accessibilityLabel("Return by \(date == today ? "today" : dateLabel(date))")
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

    var body: some View {
        PurchaseReceiptView(workspace: workspace, receiptID: receiptID)
            .toolbar {
                if workspace.active && !workspace.privacyCovered && workspace.returnReminders?[receiptID] != nil {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Edit return reminder", systemImage: "calendar") { editing = true }
                            .accessibilityIdentifier("editReturnDeadline")
                    }
                }
            }
            .sheet(isPresented: $editing) {
                ReceiptReturnReminderView(workspace: workspace, receiptID: receiptID)
            }
    }
}
