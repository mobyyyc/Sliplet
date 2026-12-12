import SwiftUI

struct ReceiptRefundsView: View {
    let workspace: ReceiptWorkspace
    let receiptID: UUID
    var allowsEditing = true
    @Environment(\.dismiss) private var dismiss
    @State private var unlinking: ReceiptRecord?
    @State private var error: String?
    @State private var confirmingPositive = false
    @State private var treatingAsPurchase = false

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
                                    if allowsEditing && ReceiptRefundLink.canLink(receipt, to: purchase, confirmPositive: true) {
                                        Button("Confirm positive refund") { confirmingPositive = true }
                                            .confirmationDialog("Confirm this refund?", isPresented: $confirmingPositive, titleVisibility: .visible) {
                                                Button("Confirm refund") { save(receipt, .link(to: purchase, confirmPositive: true)) }
                                            } message: {
                                                Text("Purchase overview will count this receipt as a refund.")
                                            }
                                    }
                                } else {
                                    Text("Original receipt unavailable").foregroundStyle(.secondary)
                                }
                                if allowsEditing { unlinkButton(for: receipt) }
                            }
                        } else if receipt.positiveRefundConfirmed == true {
                            Section("Refund classification") {
                                Text("Purchase overview counts this receipt as a refund.")
                                if allowsEditing && (receipt.current.fields.total?.minorUnits ?? 0) > 0 {
                                    Button("Treat as purchase") { treatingAsPurchase = true }
                                        .confirmationDialog("Treat this receipt as a purchase?", isPresented: $treatingAsPurchase,
                                                            titleVisibility: .visible) {
                                            Button("Treat as purchase") { save(receipt, .treatAsPurchase) }
                                        }
                                }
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
                Button("Unlink", role: .destructive) { save(refund, .unlink) }
            } message: { _ in
                Text("Both receipts stay in your wallet.")
            }
            .alert("Couldn’t update refund", isPresented: Binding(get: { error != nil }, set: {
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
                VStack(alignment: .leading, spacing: 6) {
                    Label("Total refunded", systemImage: "arrow.uturn.backward.circle")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    Text("\(total.currency.code) \(ExactInput.format(total.minorUnits, scale: total.currency.minorUnitScale))")
                        .font(.title2.weight(.semibold).monospacedDigit())
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("totalRefunded")
            }
        }
        Section {
            if refunds.isEmpty {
                Text("No refunds linked").foregroundStyle(.secondary)
            }
            ForEach(refunds) { refund in
                if allowsEditing {
                    receiptLink(refund)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            unlinkButton(for: refund).tint(.red)
                        }
                        .contextMenu { unlinkButton(for: refund) }
                } else {
                    receiptLink(refund)
                }
            }
        } header: {
            Text("Linked refunds")
        } footer: {
            if !refunds.isEmpty && totalRefunded == nil {
                Text("Check the linked receipts before using a combined total.")
            }
        }
        if allowsEditing && ReceiptRefundLink.isPurchase(purchase) {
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

    private func save(_ refund: ReceiptRecord, _ change: ReceiptRefundChange) {
        Task {
            do { try await workspace.saveRefundLink(refund, change: change) }
            catch is CancellationError {}
            catch let failure {
                error = (failure as? ReceiptRefundLinkError)?.errorDescription ?? ReceiptWorkspace.storageMessage(failure)
            }
        }
    }
}

private struct ReceiptRefundPicker: View {
    let workspace: ReceiptWorkspace
    let purchase: ReceiptRecord
    @Environment(\.dismiss) private var dismiss
    @State private var candidate: ReceiptRecord?
    @State private var error: String?
    @State private var positiveTotals = false
    @State private var query = ""

    var body: some View {
        Group {
            if !workspace.active || workspace.privacyCovered {
                ReceiptLockScreen()
            } else {
                let holders = positiveTotals ? Set(workspace.orderedReceipts.compactMap { $0.refundLink?.purchaseAssetID }) : []
                let choices = workspace.orderedReceipts.filter { receipt in
                    receipt.refundLink == nil && !holders.contains(receipt.asset.id) &&
                        (query.isEmpty || receipt.current.fields.merchant?.localizedStandardContains(query) == true) &&
                        ReceiptRefundLink.canLink(receipt, to: purchase, confirmPositive: positiveTotals)
                }
                List {
                    Section {
                        Picker("Printed total", selection: $positiveTotals) {
                            Text("Refunds").tag(false)
                            Text("Positive totals").tag(true)
                        }
                        .pickerStyle(.segmented)
                    } footer: {
                        if positiveTotals { Text("Choose a receipt that documents money returned to you.") }
                    }
                    Section {
                        if choices.isEmpty {
                            Text(query.isEmpty ? "No eligible receipts" : "No matching receipts").foregroundStyle(.secondary)
                        }
                        ForEach(choices) { record in
                            Button { candidate = record } label: {
                                ReceiptSummary(record: record).contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("refundChoice-\(record.id)")
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $query, prompt: "Search merchants")
                .disabled(workspace.saving)
            }
        }
        .navigationTitle("Choose refund")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Link this refund?", isPresented: Binding(get: { candidate != nil }, set: {
            if !$0 { candidate = nil }
        }), titleVisibility: .visible, presenting: candidate) { refund in
            Button(refund.needsPositiveRefundConfirmation ? "Confirm refund and link" : "Link refund") {
                link(refund)
            }.accessibilityIdentifier("confirmLinkRefund")
        } message: { refund in
            if refund.needsPositiveRefundConfirmation {
                Text("Purchase overview will count this receipt as a refund. The printed total will stay on the receipt.")
            }
        }
        .alert("Couldn’t link refund", isPresented: Binding(get: { error != nil }, set: {
            if !$0 { error = nil }
        })) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
    }

    private func link(_ refund: ReceiptRecord) {
        Task {
            do {
                try await workspace.saveRefundLink(refund, change: .link(to: purchase, confirmPositive: refund.needsPositiveRefundConfirmation))
                dismiss()
            } catch is CancellationError {}
            catch let failure {
                error = (failure as? ReceiptRefundLinkError)?.errorDescription ?? ReceiptWorkspace.storageMessage(failure)
            }
        }
    }
}
