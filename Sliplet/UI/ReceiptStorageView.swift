import SwiftUI

private func storageSize(_ bytes: Int64) -> String {
    bytes == 0 ? "0 KB" : bytes.formatted(.byteCount(style: .file))
}

struct ReceiptStorageView: View {
    let workspace: ReceiptWorkspace
    let open: (ReceiptRecord) -> Void
    @State private var usage: ReceiptStorageUsage?
    @State private var message: String?
    @State private var busy = false
    @State private var confirm = false
    private let labels = ["Originals", "Records & history", "Pending imports", "Recently Deleted", "Temporary files", "Database overhead"]
    private let colors: [Color] = [.orange, .blue, .mint, .purple, .pink, .gray]

    var body: some View {
        List {
            if let message {
                Section { Text(message).accessibilityIdentifier("storageMessage") }
            }
            if let usage {
                overview(usage)
                Section("Manage") {
                    NavigationLink {
                        LargestReceiptsView(workspace: workspace, open: open)
                    } label: {
                        Label("Largest Receipts", systemImage: "doc.on.doc")
                    }.accessibilityIdentifier("largestReceipts")
                    NavigationLink {
                        RecentlyDeletedView(workspace: workspace)
                    } label: {
                        Label("Recently Deleted", systemImage: "trash")
                    }
                    if usage.temporary.reclaimable > 0 {
                        Button("Clear Temporary Files") { confirm = true }
                            .accessibilityIdentifier("clearTemporaryFiles")
                    }
                }
                Section {
                    LabeledContent("Estimated reclaimable", value: storageSize(usage.temporary.reclaimable))
                    LabeledContent("Updated", value: usage.measuredAt.formatted(date: .abbreviated, time: .shortened))
                } footer: {
                    Text("Only abandoned temporary files can be cleared here. Moving receipts to Recently Deleted won’t free space. Sliplet may reuse database space after permanent deletion.")
                }
            } else if busy {
                ProgressView("Measuring storage…")
            }
        }
        .navigationTitle("Storage")
        .navigationBarTitleDisplayMode(.inline)
        .labeledContentStyle(ReceiptAdaptiveLabeledContentStyle(alignment: .center))
        .disabled(busy)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await refresh() } }
                    .disabled(busy)
            }
        }
        .task { await refresh() }
        .alert("Clear temporary files?", isPresented: $confirm) {
            Button("Clear", role: .destructive) { Task { await refresh(clearing: true) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Remove abandoned backup and reimbursement files older than 24 hours. Saved receipts, pending imports and copies in Files stay untouched.")
        }
    }

    private func overview(_ usage: ReceiptStorageUsage) -> some View {
        let sizes = usage.breakdown
        return Section {
            VStack(alignment: .leading, spacing: 12) {
                Text("Local data").foregroundStyle(.secondary)
                Text(storageSize(usage.total)).font(.largeTitle.bold()).accessibilityIdentifier("storageTotal")
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        ForEach(sizes.indices, id: \.self) { i in
                            colors[i].frame(width: proxy.size.width * CGFloat(sizes[i]) / CGFloat(max(usage.total, 1)))
                        }
                    }
                }.frame(height: 14).background(.quaternary).clipShape(Capsule()).accessibilityHidden(true)
                if let available = usage.available {
                    Text("\(storageSize(available)) available on device").font(.subheadline).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 6)
            ForEach(sizes.indices, id: \.self) { i in
                if sizes[i] > 0 {
                    LabeledContent {
                        Text(storageSize(sizes[i])).monospacedDigit()
                    } label: {
                        HStack {
                            Circle().fill(colors[i]).frame(width: 10, height: 10).accessibilityHidden(true)
                            Text(labels[i])
                        }
                    }.accessibilityElement(children: .combine)
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Allocated storage for the wallet, inbox and tracked temporary files. Database categories are estimates. External backups aren’t included.")
                if usage.inbox == nil { Text("Shared inbox unavailable. Its files aren’t counted.") }
                if usage.temporary.incomplete { Text("Some temporary files couldn’t be measured.") }
            }
        }
    }

    private func refresh(clearing: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        message = nil
        do {
            let previous = usage
            var skipped = 0
            if clearing, let previous {
                skipped = try await workspace.clearTemporaryFiles(previous.temporary.candidates)
            }
            let updated = try await workspace.measureStorage()
            usage = updated
            if clearing, let previous {
                let delta = max(0, previous.temporary.bytes - updated.temporary.bytes)
                message = (skipped > 0 ? "Some files were skipped. " : "") +
                    "Temporary storage decreased by \(storageSize(delta))."
            }
        } catch is CancellationError { }
        catch {
            usage = nil
            message = "Couldn’t finish checking storage. Tap Refresh to try again."
        }
    }
}

private struct LargestReceiptsView: View {
    let workspace: ReceiptWorkspace
    let open: (ReceiptRecord) -> Void
    @State private var selecting = false
    @State private var selected = Set<UUID>()
    @State private var pending = [ReceiptRecord]()
    @State private var failed = false
    @State private var ordered = [ReceiptRecord]()

    var body: some View {
        List {
            Section {
                ForEach(ordered) { record in
                    Button {
                        if selecting {
                            if !selected.insert(record.id).inserted { selected.remove(record.id) }
                        } else { open(record) }
                    } label: {
                        HStack {
                            if selecting {
                                Image(systemName: selected.contains(record.id) ? "checkmark.circle.fill" : "circle")
                                    .accessibilityHidden(true)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.current.fields.merchant ?? String(localized: "Receipt")).font(.headline)
                                Text(PurchasePresentation.date(record.current.fields.purchaseDate))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(storageSize(Int64(record.asset.byteCount))).foregroundStyle(.secondary)
                            if !selecting {
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                            }
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(selected.contains(record.id) ? .isSelected : [])
                    .accessibilityIdentifier("storageReceipt")
                }
            } footer: {
                if !ordered.isEmpty { Text("Sorted by original file size, including archived receipts and saved drafts.") }
            }
        }
        .overlay {
            if ordered.isEmpty { ContentUnavailableView("No saved receipts", systemImage: "doc") }
        }
        .navigationTitle("Largest Receipts")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let records = workspace.orderedReceipts
            ordered = await Task.detached { records.sorted { $0.asset.byteCount > $1.asset.byteCount } }.value
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(selecting ? "Cancel" : "Select") { selecting.toggle(); selected.removeAll() }
                    .disabled(ordered.isEmpty)
            }
        }
        .safeAreaBar(edge: .bottom) {
            if selecting {
                Button(role: .destructive) {
                    pending = ordered.filter { selected.contains($0.id) }
                } label: {
                    Text("Delete").fontWeight(.semibold).padding(.horizontal, 14)
                }
                .buttonStyle(ReceiptSecondaryStyle())
                .tint(.red)
                .disabled(selected.isEmpty || workspace.saving)
                .accessibilityIdentifier("storageTrashSelection")
                .modifier(ReceiptActionBarLayout())
            }
        }
        .alert(pending.count == 1 ? "Delete receipt?" : "Delete \(pending.count) receipts?", isPresented: Binding(
            get: { !pending.isEmpty }, set: { if !$0 { pending = [] } }
        ), presenting: pending) { records in
            Button("Delete", role: .destructive) {
                Task {
                    do {
                        try await workspace.trashFromStorage(records)
                        let deleted = Set(records.map(\.id))
                        ordered.removeAll { deleted.contains($0.id) }
                        selected.removeAll()
                        selecting = false
                    } catch { failed = true }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Deleted receipts and their originals stay in Recently Deleted for 30 days. This won’t free up space immediately.")
        }
        .alert("Couldn’t delete receipts", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: { Text("No receipts were deleted. Reopen Storage and try again.") }
    }
}
