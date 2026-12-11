import SwiftUI

struct ReceiptRefundsView: View {
    let workspace: ReceiptWorkspace
    let receiptID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var unlinking: ReceiptRecord?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if !workspace.active || workspace.privacyCovered {
                    ReceiptLockScreen()
                } else if let receipt = workspace.receipts.first(where: { $0.id == receiptID }) {
                    List {
                        if let link = receipt.refundLink {
                            Section("Original purchase") {
                                if let purchase = workspace.receipts.first(where: link.matches) {
                                    receiptLink(purchase)
                                } else {
                                    Text("Original receipt unavailable").foregroundStyle(.secondary)
                                }
                                unlinkButton(for: receipt)
                            }
                        } else {
                            purchaseSections(receipt)
                        }
                    }
                    .listStyle(.insetGrouped)
                    .disabled(workspace.saving)
                } else {
                    ContentUnavailableView("Receipt unavailable", systemImage: "doc.questionmark")
                }
            }
            .navigationTitle("Refunds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.disabled(workspace.saving)
                        .accessibilityIdentifier("closeRefunds")
                }
            }
            .confirmationDialog("Unlink refund receipt?", isPresented: Binding(get: { unlinking != nil }, set: {
                if !$0 { unlinking = nil }
            }), titleVisibility: .visible, presenting: unlinking) { refund in
                Button("Unlink", role: .destructive) {
                    Task {
                        do { try await workspace.saveRefundLink(refund, purchase: nil) }
                        catch is CancellationError {}
                        catch let failure { error = ReceiptWorkspace.storageMessage(failure) }
                    }
                }
            } message: { _ in
                Text("Both receipts stay in your wallet.")
            }
            .alert("Couldn’t unlink refund", isPresented: Binding(get: { error != nil }, set: {
                if !$0 { error = nil }
            })) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
        }
        .interactiveDismissDisabled(workspace.saving)
    }

    @ViewBuilder private func purchaseSections(_ purchase: ReceiptRecord) -> some View {
        let refunds = workspace.linkedRefunds(for: purchase)
        let totalRefunded = ReceiptRefundLink.totalRefunded(refunds, for: purchase)
        if let total = totalRefunded {
            Section {
                LabeledContent("Total refunded", value: "\(total.currency.code) \(ExactInput.format(total.minorUnits, scale: total.currency.minorUnitScale))")
                    .accessibilityIdentifier("totalRefunded")
            }
        }
        Section {
            if refunds.isEmpty {
                Text("No refunds linked").foregroundStyle(.secondary)
            }
            ForEach(refunds) { refund in
                receiptLink(refund)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        unlinkButton(for: refund).tint(.red)
                    }
                    .contextMenu { unlinkButton(for: refund) }
            }
        } header: {
            Text("Linked refunds")
        } footer: {
            if !refunds.isEmpty && totalRefunded == nil {
                Text("Check the linked receipts before using a combined total.")
            }
        }
        if ReceiptRefundLink.isPurchase(purchase) {
            Section {
                NavigationLink {
                    ReceiptRefundPicker(workspace: workspace, purchase: purchase)
                } label: {
                    Label("Link refund receipt", systemImage: "link")
                }
                .accessibilityIdentifier("chooseRefund")
            }
        }
    }

    private func receiptLink(_ record: ReceiptRecord) -> some View {
        NavigationLink {
            PurchaseReceiptView(workspace: workspace, receiptID: record.id)
        } label: {
            ReceiptSummary(record: record)
        }
        .accessibilityIdentifier("refundAttachment-\(record.id)")
    }

    private func unlinkButton(for refund: ReceiptRecord) -> some View {
        Button("Unlink refund", systemImage: "minus.circle", role: .destructive) { unlinking = refund }
    }
}

private struct ReceiptRefundPicker: View {
    let workspace: ReceiptWorkspace
    let purchase: ReceiptRecord
    @Environment(\.dismiss) private var dismiss
    @State private var candidate: ReceiptRecord?
    @State private var error: String?

    var body: some View {
        Group {
            if !workspace.active || workspace.privacyCovered {
                ReceiptLockScreen()
            } else {
                let choices = workspace.orderedReceipts.filter {
                    $0.refundLink == nil && ReceiptRefundLink.canLink($0, to: purchase)
                }
                if choices.isEmpty {
                    ContentUnavailableView("No unlinked refund receipts", systemImage: "doc.text",
                        description: Text("Import and finish a refund receipt with a negative total in \(purchase.current.fields.total?.currency.code ?? "the purchase currency")."))
                } else {
                    List(choices) { record in
                        Button { candidate = record } label: {
                            ReceiptSummary(record: record).contentShape(.rect)
                        }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("refundChoice-\(record.id)")
                    }
                    .listStyle(.insetGrouped)
                    .disabled(workspace.saving)
                }
            }
        }
        .navigationTitle("Choose refund")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Link this refund?", isPresented: Binding(get: { candidate != nil }, set: {
            if !$0 { candidate = nil }
        }), titleVisibility: .visible, presenting: candidate) { refund in
            Button("Link refund") { link(refund) }.accessibilityIdentifier("confirmLinkRefund")
        }
        .alert("Couldn’t link refund", isPresented: Binding(get: { error != nil }, set: {
            if !$0 { error = nil }
        })) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
    }

    private func link(_ refund: ReceiptRecord) {
        Task {
            do {
                try await workspace.saveRefundLink(refund, purchase: purchase)
                dismiss()
            } catch is CancellationError {}
            catch let failure {
                error = (failure as? ReceiptRefundLinkError)?.errorDescription ?? ReceiptWorkspace.storageMessage(failure)
            }
        }
    }
}
