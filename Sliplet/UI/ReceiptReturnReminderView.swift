import SwiftUI

struct ReceiptReturnReminderView: View {
    @Bindable var workspace: ReceiptWorkspace
    let receiptID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var deadline: Date
    @State private var notify: Bool
    @State private var error: String?
    @State private var confirmRemoval = false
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
                        Section {
                            DatePicker("Return by", selection: $deadline, displayedComponents: .date)
                                .environment(\.calendar, ReceiptDateSelection.calendar())
                                .accessibilityIdentifier("returnByDate")
                            Toggle("Notify me", isOn: $notify).accessibilityIdentifier("returnNotifyToggle")
                        } footer: {
                            if let notificationDate {
                                Text("Reminder: \(notificationDate.formatted(date: .abbreviated, time: .shortened))")
                            } else if notify {
                                Text("You can keep this date. There’s no future notification time for it.")
                            } else {
                                Text("The date stays with this receipt.")
                            }
                        }
                        if workspace.returnReminders?[receiptID] != nil {
                            Section {
                                Button("Remove reminder", role: .destructive) { confirmRemoval = true }
                                    .accessibilityIdentifier("removeReturnReminder")
                            }
                        }
                        if let error {
                            Section { Text(error).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            .navigationTitle("Return reminder").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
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
            .disabled(workspace.saving || workspace.privacyCovered)
            .confirmationDialog("Remove this return reminder?", isPresented: $confirmRemoval, titleVisibility: .visible) {
                Button("Remove reminder", role: .destructive) { save(nil) }
                    .accessibilityIdentifier("confirmRemoveReturnReminder")
            }
            .alert("Date saved", isPresented: $savedWithoutNotification) {
                Button("Done") { dismiss() }
            } message: {
                Text("A notification couldn’t be scheduled. You can check notification permissions in iPhone Settings.")
            }
        }
        .interactiveDismissDisabled(workspace.saving)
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
