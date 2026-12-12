import SwiftUI

enum ReceiptReturnHandlingAction: Equatable {
    case markHandled, reopen

    init(isHandled: Bool) { self = isHandled ? .reopen : .markHandled }

    var title: String { self == .markHandled ? "Mark as handled" : "Reopen return" }
    var symbol: String { self == .markHandled ? "checkmark.circle" : "arrow.uturn.backward" }
    var confirmationTitle: String { self == .markHandled ? "Mark this return as handled?" : "Reopen this return?" }
    var confirmationMessage: String {
        self == .markHandled ? "Sliplet will cancel notifications for this return." :
            "You can turn notifications back on for a future deadline."
    }
}

struct ReceiptReturnReminderView: View {
    @Bindable var workspace: ReceiptWorkspace
    let receiptID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var deadline: Date
    @State private var notify: Bool
    @State private var error: String?
    @State private var confirmRemoval = false
    @State private var confirmHandlingChange = false
    @State private var savedWithoutNotification = false

    init(workspace: ReceiptWorkspace, receiptID: UUID) {
        self.workspace = workspace
        self.receiptID = receiptID
        let existing = workspace.returnReminders?[receiptID]
        let savedDate = existing.flatMap { ReceiptDateSelection.date(ExactInput.dateText($0.returnBy)) }
        _deadline = State(initialValue: savedDate ?? Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now)
        _notify = State(initialValue: existing == nil || existing?.notifyAt != nil)
    }

    private var returnBy: ReceiptDate? { ExactInput.date(ReceiptDateSelection.text(deadline)) }
    private var existing: ReceiptReturnReminder? { workspace.returnReminders?[receiptID] }
    private var isHandled: Bool { existing?.isHandled == true }
    private var handlingAction: ReceiptReturnHandlingAction { .init(isHandled: isHandled) }
    private var notificationDate: Date? {
        guard notify, let returnBy else { return nil }
        return ReceiptReturnReminder.notificationDate(for: returnBy)
    }

    var body: some View {
        NavigationStack {
            Group {
                if workspace.privacyCovered {
                    ReceiptLockScreen()
                } else {
                    Form {
                        if let existing, let handledAt = existing.handledAt {
                            Section {
                                LabeledContent("Handled", value: handledAt.formatted(date: .abbreviated, time: .omitted))
                                let dateText = ExactInput.dateText(existing.returnBy)
                                LabeledContent("Return deadline", value: ReceiptDateSelection.date(dateText)?
                                    .formatted(date: .abbreviated, time: .omitted) ?? dateText)
                            }
                        } else {
                            dateEditor
                        }
                        if existing != nil {
                            Section {
                                Button(handlingAction.title, systemImage: handlingAction.symbol) { confirmHandlingChange = true }
                                    .accessibilityIdentifier("changeReturnHandled")
                                Button(isHandled ? "Remove return" : "Remove reminder", role: .destructive) { confirmRemoval = true }
                                    .accessibilityIdentifier("removeReturnReminder")
                            }
                        }
                        if let error {
                            Section { Text(error).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            .navigationTitle(isHandled ? "Return details" : "Return reminder").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(isHandled ? "Done" : "Cancel") { dismiss() } }
                if !isHandled {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            guard let returnBy else { return }
                            let time = notificationDate
                            save(ReceiptReturnReminder(token: UUID(), returnBy: returnBy, notifyAt: time))
                        }
                        .accessibilityIdentifier("saveReturnReminder")
                        .disabled(returnBy == nil)
                    }
                }
            }
            .disabled(workspace.saving || workspace.privacyCovered)
            .confirmationDialog(isHandled ? "Remove this return?" : "Remove this return reminder?",
                                isPresented: $confirmRemoval, titleVisibility: .visible) {
                Button(isHandled ? "Remove return" : "Remove reminder", role: .destructive) { save(nil) }
                    .accessibilityIdentifier("confirmRemoveReturnReminder")
            }
            .confirmationDialog(handlingAction.confirmationTitle, isPresented: $confirmHandlingChange,
                                titleVisibility: .visible, presenting: handlingAction) { action in
                Button(action.title) { changeHandling(action) }.accessibilityIdentifier("confirmReturnHandled")
            } message: { action in
                Text(action.confirmationMessage)
            }
            .alert("Date saved", isPresented: $savedWithoutNotification) {
                Button("Done") { dismiss() }
            } message: {
                Text("A notification couldn’t be scheduled. You can check notification permissions in iPhone Settings.")
            }
        }
        .interactiveDismissDisabled(workspace.saving)
    }

    private var dateEditor: some View {
        Section {
            DatePicker("Return by", selection: $deadline, displayedComponents: .date)
                .environment(\.calendar, ReceiptDateSelection.calendar())
                .accessibilityIdentifier("returnByDate")
            Toggle(isOn: $notify) { Label("Notify me", systemImage: notify ? "bell.fill" : "bell") }
                .accessibilityIdentifier("returnNotifyToggle")
        } footer: {
            if let notificationDate {
                Text("Reminder: \(notificationDate.formatted(date: .abbreviated, time: .shortened))")
            } else if notify {
                Text("You can keep this date. There’s no future notification time for it.")
            } else {
                Text("The date stays with this receipt.")
            }
        }
    }

    private func changeHandling(_ action: ReceiptReturnHandlingAction) {
        error = nil
        Task {
            do {
                try await workspace.setReturnHandled(action == .markHandled, receiptID: receiptID)
                dismiss()
            } catch is CancellationError {
                dismiss()
            } catch {
                self.error = ReceiptWorkspace.storageMessage(error)
            }
        }
    }

    private func save(_ reminder: ReceiptReturnReminder?) {
        error = nil
        Task {
            do {
                let scheduled = try await workspace.saveReturnReminder(reminder, receiptID: receiptID)
                if reminder?.notifyAt != nil, !scheduled { savedWithoutNotification = true }
                else { dismiss() }
            } catch is CancellationError {
                dismiss()
            } catch {
                self.error = ReceiptWorkspace.storageMessage(error)
            }
        }
    }
}
