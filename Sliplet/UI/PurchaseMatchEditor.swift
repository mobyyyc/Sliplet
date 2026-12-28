import SwiftUI

struct PurchaseMatchEditor: View {
    let workspace: ReceiptWorkspace
    let current: PurchaseHistoryEntry
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selection: PurchaseHistoryEntry?
    @State private var saving = false
    @State private var failed = false
    @State private var results: [PurchaseHistoryEntry] = []
    @State private var loading = true

    var body: some View {
        NavigationStack {
            if workspace.active && !workspace.privacyCovered {
                List {
                    Section {
                        ForEach(results) { entry in
                            Button { selection = entry } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.line.description ?? entry.line.paperName).font(.headline)
                                    Text([entry.record.current.fields.merchant, entry.line.sku,
                                          PurchasePresentation.date(entry.record.current.fields.purchaseDate)]
                                        .compactMap { $0 }.joined(separator: " · "))
                                    if let amount = entry.line.amount { Text(PurchasePresentation.price(amount)) }
                                    if current.excluded(with: entry) { Text("Marked different").foregroundStyle(.secondary) }
                                    else if current.confirmed(with: entry) { Text("Confirmed").foregroundStyle(.secondary) }
                                }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("manualPurchase-" + entry.line.id.uuidString)
                        }
                    } header: {
                        Text("Match with \(current.line.paperName)").textCase(nil)
                    }
                }
                .overlay {
                    if loading { ProgressView() }
                    else if results.isEmpty { ContentUnavailableView("No other items found", systemImage: "magnifyingglass") }
                }
                .disabled(saving || loading)
                .searchable(text: $query, prompt: "Item, store or code")
                .task(id: query) {
                    loading = true
                    let records = workspace.orderedReceipts, source = current
                    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !term.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
                    guard !Task.isCancelled else { return }
                    let job = Task.detached(priority: .userInitiated) {
                        var linked = [PurchaseHistoryEntry](), others = [PurchaseHistoryEntry]()
                        for record in records where record.id != source.record.id && record.asset.sha256 != source.record.asset.sha256 {
                            if Task.isCancelled { break }
                            for line in record.current.fields.items {
                                let entry = PurchaseHistoryEntry(record: record, line: line)
                                guard entry.isPurchase, term.isEmpty ||
                                    [line.description, line.sku, record.current.fields.merchant].contains(where: {
                                        $0?.localizedStandardContains(term) == true
                                    }) else { continue }
                                if entry.confirmed(with: source) || entry.excluded(with: source) { linked.append(entry) }
                                else { others.append(entry) }
                            }
                        }
                        return linked + others
                    }
                    let items = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
                    guard !Task.isCancelled else { return }
                    results = items
                    loading = false
                }
                .navigationTitle("Manage matches")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }.disabled(saving)
                    }
                }
                .confirmationDialog("Update match?", isPresented: Binding(
                    get: { selection != nil }, set: { if !$0 { selection = nil } }
                ), titleVisibility: .visible, presenting: selection) { entry in
                    if current.excluded(with: entry) {
                        Button("Clear exclusion") { save(entry, nil) }
                    } else {
                        if !current.confirmed(with: entry) {
                            Button("Same product") { save(entry, .sameProduct) }
                        }
                        Button("Different products", role: .destructive) { save(entry, .differentProduct) }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { entry in
                    let pair = current.line.paperName + " · " + entry.line.paperName
                    if !current.groupIDs.isDisjoint(with: entry.groupIDs) {
                        Text("\(pair)\nMarking different removes the selected item from groups shared with this purchase and clears this pair’s price comparison.")
                    } else if current.confirmed(with: entry) {
                        Text("\(pair)\nMarking different clears this pair’s link and any saved price comparison.")
                    } else {
                        Text("\(pair)\nThis changes only this pair. It doesn’t verify pack size or prices.")
                    }
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .alert("Couldn’t update match", isPresented: $failed) {
            Button("Close") { dismiss() }
        } message: { Text("Reopen purchase history and try again.") }
    }

    private func save(_ entry: PurchaseHistoryEntry, _ verdict: PurchaseLinkDecision.Verdict?) {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await workspace.savePurchaseDecision(first: current.record, line: current.line.id,
                    second: entry.record, line: entry.line.id, verdict: verdict, pack: .unknown,
                    separateSecond: verdict == .differentProduct)
                dismiss()
            } catch { failed = true }
        }
    }
}
