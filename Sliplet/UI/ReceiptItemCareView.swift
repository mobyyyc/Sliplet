import SwiftUI

struct ReceiptItemCareView: View {
    let workspace: ReceiptWorkspace
    @Environment(\.dismiss) private var dismiss
    @State private var receipt: ReceiptRecord
    private let item: ReceiptLine
    @State private var status: ReceiptItemCare.Status
    @State private var note: String
    @State private var refund: UUID?
    @State private var warranty: Deadline
    @State private var returns: Deadline
    @State private var message: String?
    @State private var saved = false

    struct Deadline {
        var enabled: Bool
        var date: Date
        var notify: Bool

        init(_ value: ReceiptReturnReminder?, fallback: Date) {
            enabled = value != nil
            date = value.flatMap { ReceiptDateSelection.date(ExactInput.dateText($0.returnBy)) } ?? fallback
            notify = (value?.notifyAt ?? .distantPast) > .now
        }

        var day: ReceiptDate? { ExactInput.date(ReceiptDateSelection.text(date)) }
        var alert: Date? { day.flatMap { ReceiptReturnReminder.notificationDate(for: $0) } }

        func reminder(warranty: Bool, active: Bool) throws -> ReceiptReturnReminder? {
            guard enabled else { return nil }
            guard let day else { throw ReceiptValidationError.invalidDate }
            return ReceiptReturnReminder(token: UUID(), returnBy: day, notifyAt: active && notify ? alert : nil,
                                         isWarranty: warranty)
        }
    }

    init(workspace: ReceiptWorkspace, receipt: ReceiptRecord, item: ReceiptLine) {
        self.workspace = workspace
        _receipt = State(initialValue: receipt)
        self.item = item
        let existing = receipt.care(for: item.id)
        _status = State(initialValue: existing?.status ?? .kept)
        _note = State(initialValue: existing?.note ?? "")
        _refund = State(initialValue: workspace.linkedRefunds(for: receipt).first { existing?.matches($0) == true }?.id)
        let start = ReceiptDateSelection.date(ExactInput.dateText(receipt.current.fields.purchaseDate)) ?? .now
        let calendar = ReceiptDateSelection.calendar()
        _warranty = State(initialValue: Deadline(existing?.warranty, fallback: calendar.date(byAdding: .year, value: 1, to: start) ?? start))
        _returns = State(initialValue: Deadline(existing?.returns, fallback: calendar.date(byAdding: .day, value: 30, to: start) ?? start))
    }

    var body: some View {
        Group {
            if workspace.active && !workspace.privacyCovered {
                Form {
                    Section {
                        Picker("Status", selection: $status) {
                            ForEach(ReceiptItemCare.Status.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        if status != .kept {
                            let options = workspace.linkedRefunds(for: receipt)
                            if !options.isEmpty {
                                Picker("Refund", selection: $refund) {
                                    Text("None").tag(nil as UUID?)
                                    ForEach(options) { row in
                                        Text(refundLabel(row)).tag(Optional(row.id))
                                    }
                                }
                            } else {
                                Text("To attach a refund, first link its receipt to this purchase.").font(.footnote)
                            }
                        }
                    } header: { Text(item.paperName) } footer: {
                        Text("Status is for this item only. Receipt totals stay the same.")
                    }
                    deadline("Return by", $returns)
                    deadline("Warranty ends", $warranty)
                    Section("Notes") {
                        TextField("Coverage, returned quantity or reference", text: $note, axis: .vertical)
                            .lineLimit(2...8)
                        if !ReceiptOrganization.isValidNote(note) {
                            Text("Shorten the note to 500 characters.").foregroundStyle(.red)
                        }
                    }
                }
                .environment(\.calendar, ReceiptDateSelection.calendar())
                .disabled(workspace.saving)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { Task { await save() } }
                            .disabled(workspace.saving || !ReceiptOrganization.isValidNote(note))
                            .accessibilityIdentifier("saveItemCare")
                    }
                }
            } else { ReceiptLockScreen() }
        }
        .navigationTitle("Returns & warranty").navigationBarTitleDisplayMode(.inline)
        .alert(saved ? "Dates saved" : "Couldn’t save", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { if saved { dismiss() } }
        } message: { Text(message ?? "") }
    }

    private func refundLabel(_ row: ReceiptRecord) -> String {
        [PurchasePresentation.date(row.current.fields.purchaseDate),
         row.current.fields.total.map { PurchasePresentation.price($0) }].compactMap { $0 }.joined(separator: " · ")
    }

    private func deadline(_ label: String, _ draft: Binding<Deadline>) -> some View {
        Section {
            Toggle(label, isOn: draft.enabled)
            if draft.wrappedValue.enabled {
                DatePicker("Date", selection: draft.date, displayedComponents: .date)
                if status != .returned, let alert = draft.wrappedValue.alert {
                    Toggle("Remind me", isOn: draft.notify)
                    if draft.wrappedValue.notify {
                        Text(alert.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func save() async {
        do {
            let link = status == .kept ? nil : workspace.linkedRefunds(for: receipt).first { $0.id == refund }
            let value = try ReceiptItemCare(lineID: item.id, status: status,
                warranty: warranty.reminder(warranty: true, active: status != .returned),
                returns: returns.reminder(warranty: false, active: status != .returned),
                note: ReceiptOrganization.normalizedNote(note), refundID: link?.id, refundAssetID: link?.asset.id)
            if try await workspace.saveItemCare(receipt, value: value) { dismiss() }
            else {
                saved = true
                message = "Some notifications couldn’t be scheduled. Check notification access in Settings."
            }
        } catch {
            message = "Reopen the item and try again."
        }
    }
}
