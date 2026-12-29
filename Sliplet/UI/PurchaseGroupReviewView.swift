import SwiftUI

struct PurchaseGroupReview: Identifiable {
    let id = UUID()
    let records: [UUID: ReceiptRecord]
    let preview: PurchaseOrganizationPreview
    var groups: [PurchaseGroupDraft]

    init(records: [ReceiptRecord], preview: PurchaseOrganizationPreview, pairs: [PurchaseShortlist.Candidate],
         local: PurchaseMatchProgress, cloud: PurchaseMatchProgress) {
        self.records = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        self.preview = preview
        groups = PurchaseGroupDraft.proposals(pairs, records: self.records, local: local, cloud: cloud)
    }
}

struct PurchaseGroupReviewView: View {
    let workspace: ReceiptWorkspace
    @State var review: PurchaseGroupReview
    let saved: (PurchaseGroupChange?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var applying = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            if workspace.active && !workspace.privacyCovered {
                let choices = review.groups.compactMap(\.choice)
                let ungrouped = review.preview.lines.count - review.groups.reduce(0) { $0 + $1.included.count }
                List {
                    Section {
                        LabeledContent("Receipts checked", value: "\(review.preview.selectedReceipts)")
                        LabeledContent("Receipts set aside", value: "\(review.preview.selectedReceipts - review.preview.eligibleReceipts)")
                        LabeledContent("Suggested groups", value: "\(review.groups.count)")
                        LabeledContent("Items outside groups", value: "\(ungrouped)")
                    } footer: {
                        Text("Tap items to leave them out or separate variants. Only marked groups are saved. Prices and receipt details stay unchanged.")
                    }
                    ForEach($review.groups) { $group in
                        PurchaseGroupCard(group: $group, records: review.records) { variant in
                            review.groups.append(variant)
                        }
                    }
                }
                .disabled(applying)
                .navigationTitle("Review groups")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }.disabled(applying)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Apply (\(choices.count))") {
                            applying = true
                            let change = PurchaseGroupChange(choices: choices, records: review.records)
                            Task {
                                defer { applying = false }
                                do { saved(try await workspace.applyPurchaseGroups(change)) }
                                catch { failed = true }
                            }
                        }.disabled(choices.isEmpty || applying).accessibilityIdentifier("applyPurchaseGroups")
                    }
                }
            }
        }
        .interactiveDismissDisabled(applying)
        .alert("Couldn’t save groups", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("A receipt or a previous decision may have changed. Nothing was saved. Close this review and find matches again.")
        }
    }
}

private struct PurchaseGroupCard: View {
    @Binding var group: PurchaseGroupDraft
    let records: [UUID: ReceiptRecord]
    let separate: (PurchaseGroupDraft) -> Void

    var body: some View {
        Section {
            ForEach(group.rows) { row in
                if let record = records[row.id.receiptID],
                   let line = record.current.fields.items.first(where: { $0.id == row.id.lineID }) {
                    Button { group.toggle(row.id) } label: {
                        let anchorIncluded = group.rows.first.map { !group.removed.contains($0.id) } ?? false
                        item(record, line, hint: anchorIncluded ? row.hint : nil, included: !group.removed.contains(row.id))
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(group.removed.contains(row.id) ? "Excluded" : "Included")
                }
            }
            if group.removed.count >= 2 && !group.included.isEmpty {
                Button("Separate excluded items") {
                    if let variant = group.split() { separate(variant) }
                }
            }
            Picker("Decision", selection: $group.verdict) {
                Text("Skip").tag(PurchaseLinkDecision.Verdict?.none)
                Text("Same product").tag(PurchaseLinkDecision.Verdict?.some(.sameProduct))
                if group.included.count == 2 {
                    Text("Different products").tag(PurchaseLinkDecision.Verdict?.some(.differentProduct))
                }
            }
            .disabled(group.included.count < 2)
            .accessibilityIdentifier("purchaseGroupDecision")
        } footer: {
            if group.included.count > 2 { Text("Keep two items to mark them as different.") }
        }
    }

    private func item(_ record: ReceiptRecord, _ line: ReceiptLine, hint: String?, included: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: included ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(included ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(line.description ?? line.paperName).font(.body.weight(.medium))
                Text((record.current.fields.merchant ?? String(localized: "Unknown store")) + " · " +
                     PurchasePresentation.date(record.current.fields.purchaseDate))
                let details = [line.sku, line.quantity.map { ExactInput.format($0.coefficient, scale: $0.scale) },
                               line.unit, PurchasePresentation.recordedUnitPrice(line)].compactMap { $0 }
                if !details.isEmpty { Text(details.joined(separator: " · ")) }
                if let amount = line.amount { Text(PurchasePresentation.price(amount)).monospacedDigit() }
                if let hint { Text(hint).foregroundStyle(.secondary) }
            }.font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
