import SwiftUI

extension ReceiptWorkspace {
    // Temporary search and overview filters must not change wallet membership.
    func organizationRecords(currentWallet: Bool) -> [ReceiptRecord] {
        guard currentWallet else { return orderedReceipts }
        switch walletScope {
        case .all: return orderedReceipts.filter { !$0.isArchived }
        case .favorites: return orderedReceipts.filter(\.isStarred)
        case .collection:
            guard let activeWallet else { return [] }
            let ids = members(of: activeWallet)
            return orderedReceipts.filter { !$0.isArchived && ids.contains($0.id) }
        }
    }
}

struct PurchaseOrganizationLink: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let workspace: ReceiptWorkspace

    var body: some View {
        NavigationLink {
            PurchaseOrganizationView(workspace: workspace)
        } label: {
            if typeSize.isAccessibilitySize {
                Text("Organize purchases").fixedSize(horizontal: false, vertical: true)
            } else {
                Label("Organize purchases", systemImage: "rectangle.stack.badge.plus")
            }
        }
        .accessibilityIdentifier("organizePurchases")
    }
}

private struct PurchaseOrganizationView: View {
    let workspace: ReceiptWorkspace
    @State private var period = PurchaseOrganizationPreview.Period.month
    @State private var currentWallet = false
    @State private var includeUndated = false
    @State private var now = Date()
    @State private var result: (request: Request, preview: PurchaseOrganizationPreview)?
    @State private var review: PurchaseGroupReview?
    @State private var undo: PurchaseGroupChange?
    @State private var undoFailed = false
    @State private var undoing = false
    @State private var run = PurchaseMatchingRun()
    @State private var undatedCount = 0

    private struct Request: Equatable {
        let window: PurchaseOrganizationPreview.Window
        let currentWallet: Bool
        let scope: ReceiptWalletScope
        let includeUndated: Bool
        let version: Int
        let snapshot: Int
    }

    var body: some View {
        Group {
            if workspace.active && !workspace.privacyCovered {
                let window = PurchaseOrganizationPreview.Window(period, now: now)
                let request = Request(window: window, currentWallet: currentWallet, scope: workspace.walletScope,
                                      includeUndated: includeUndated, version: workspace.browseVersion,
                                      snapshot: workspace.purchaseSnapshotVersion)
                Form {
                    if let undo {
                        Section {
                            Button("Undo last group changes") {
                                undoing = true
                                Task {
                                    defer { undoing = false }
                                    do {
                                        _ = try await workspace.applyPurchaseGroups(undo)
                                        self.undo = nil
                                    } catch { undoFailed = true }
                                }
                            }.disabled(undoing).accessibilityIdentifier("undoPurchaseGroups")
                        } footer: {
                            Text("Changes saved. Undo is available here until you leave or apply another review.")
                        }
                    }
                    Section {
                        Picker("Receipts", selection: $currentWallet) {
                            Text("All wallets").tag(false)
                            Text("Current wallet").tag(true)
                        }.accessibilityIdentifier("organizeScope")
                        Picker("Period", selection: $period) {
                            ForEach(PurchaseOrganizationPreview.Period.allCases, id: \.self) {
                                Text($0.rawValue).tag($0)
                            }
                        }.accessibilityIdentifier("organizePeriod")
                    } header: {
                        Text(window.start.formatted(date: .abbreviated, time: .omitted) + " – " +
                             window.end.formatted(date: .abbreviated, time: .omitted))
                            .textCase(nil).accessibilityIdentifier("organizeDates")
                    } footer: {
                        Text(currentWallet ? "\(workspace.walletSummary.title) without search filters." :
                             "Includes archived receipts. Each receipt counts once across wallets.")
                    }
                    if undatedCount > 0 {
                        Section {
                            Toggle("Include undated receipts (\(undatedCount))", isOn: $includeUndated)
                                .tint(.green)
                                .accessibilityIdentifier("organizeUndated")
                        } footer: {
                            Text("These receipts have no purchase date and may fall outside this period. Including them won’t change their dates or review status.")
                        }
                    }
                    if let result, result.request == request {
                        let preview = result.preview
                        Section {
                            count("Selected receipts", preview.selectedReceipts)
                            count("Receipts with eligible items", preview.eligibleReceipts)
                            if preview.undatedEligible > 0 {
                                count("Undated receipts included", preview.undatedEligible)
                            }
                            count("Eligible items", preview.lines.count)
                            LabeledContent("Processing", value: "On this device")
                        } header: {
                            Text("Preview")
                        } footer: {
                            Text("Finding matches uses saved items on this device. Nothing is linked automatically.")
                        }
                        if preview.eligibleReceipts > 1 {
                            PurchaseMatchingSection(workspace: workspace, run: run, preview: preview,
                                currentWallet: currentWallet, version: request.snapshot,
                                dates: window.start.formatted(date: .abbreviated, time: .omitted) + " – " +
                                    window.end.formatted(date: .abbreviated, time: .omitted), review: $review)
                                .id(ObjectIdentifier(run))
                        }
                        Section("Set aside") {
                            count("Duplicate scans", preview.duplicates)
                            count("Refund receipts", preview.refunds)
                            count("Receipts needing review", preview.drafts)
                            count("Items without source text", preview.missingEvidence)
                            count("Non-purchase lines", preview.nonPurchases)
                        }
                    } else {
                        ProgressView("Checking receipts")
                    }
                }
                .sheet(item: $review) { snapshot in
                    PurchaseGroupReviewView(workspace: workspace, review: snapshot) { change in
                        undo = change
                        review = nil
                    }
                }
                .alert("Couldn’t undo changes", isPresented: $undoFailed) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("A receipt may have changed. No later edits were overwritten.")
                }
                .onDisappear { run.cancel() }
                .task(id: request) {
                    run.cancel()
                    run = PurchaseMatchingRun()
                    let records = workspace.organizationRecords(currentWallet: request.currentWallet)
                    let job = Task.detached(priority: .userInitiated) {
                        PurchaseOrganizationPreview(records: records, window: request.window,
                                                    includeUndated: request.includeUndated)
                    }
                    let result = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
                    guard !Task.isCancelled else { return }
                    undatedCount = result.undated
                    self.result = (request, result)
                }
            } else {
                ContentUnavailableView("Wallet locked", systemImage: "lock")
            }
        }
        .onChange(of: workspace.privacyCovered || !workspace.active) { _, locked in
            if locked { review = nil; undo = nil }
        }
        .navigationTitle("Organize purchases")
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in now = Date() }
        .onChange(of: currentWallet) { _, _ in includeUndated = false }
    }

    private func count(_ label: String, _ number: Int) -> some View {
        LabeledContent(label) { Text(number, format: .number).monospacedDigit() }
    }
}
