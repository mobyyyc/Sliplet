import SwiftUI
import FoundationModels

private struct MatchDestination: Equatable {
    let model: ReceiptAIModel
    let credentialID: UUID
    let endpoint: ReceiptCustomEndpoint?
    let title: String

    @MainActor init?(_ connection: ReceiptAIConnection) {
        guard connection.canUseAI, let id = connection.preferences.credentialID else { return nil }
        model = connection.activeModel
        credentialID = id
        endpoint = connection.endpoint
        title = connection.destination + " · " + connection.modelTitle
    }
}

@MainActor @Observable
final class PurchaseMatchingRun {
    private(set) var candidates: [PurchaseShortlist.Candidate]?
    private(set) var uncertain: [PurchaseMatchBatch.Pair] = []
    private(set) var uploadable: [PurchaseMatchBatch.Pair] = []
    private(set) var local = PurchaseMatchProgress()
    private(set) var remote = PurchaseMatchProgress()
    private(set) var message: String?
    private(set) var busy = false
    private(set) var completed = 0
    private(set) var total = 0
    fileprivate private(set) var destination: MatchDestination?
    @ObservationIgnored private var job: Task<Void, Never>?

    func cancel() {
        job?.cancel()
        job = nil
        if busy { message = "Stopped. No purchases were changed." }
        busy = false
    }

    private func start(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        message = nil
        completed = 0
        total = 0
        job = Task {
            do {
                try Task.checkCancellation()
                try await work()
            } catch {
                guard !Task.isCancelled else { return }
                message = "Couldn’t finish. Try again to continue where you left off."
            }
            guard !Task.isCancelled else { return }
            busy = false
            job = nil
        }
    }

    func find(records: [ReceiptRecord], eligible: [PurchaseEvidence]) {
        start { [self] in
            let worker = Task.detached(priority: .userInitiated) {
                let pairs = try PurchaseShortlist(records: records, eligible: eligible).pairs
                let inputs = pairs.filter { $0.reason.needsReview }.map(\.input)
                let unique = PurchaseMatchProgress().remaining(inputs)
                return (pairs, unique, unique.filter(\.safeForUpload))
            }
            let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
            try Task.checkCancellation()
            candidates = result.0
            uncertain = result.1
            uploadable = result.2
        }
    }

    fileprivate func check(_ target: MatchDestination?, workspace: ReceiptWorkspace, version: Int) {
        start { [self] in
            @MainActor func validate() throws {
                try Task.checkCancellation()
                guard workspace.active, !workspace.privacyCovered, workspace.purchaseSnapshotVersion == version,
                      target == nil || target == MatchDestination(workspace.aiConnection) else {
                    throw CancellationError()
                }
            }
            try validate()
            if let target, destination != target {
                destination = target
                remote = PurchaseMatchProgress()
            }
            let inputs = target == nil ? uncertain : uploadable
            let pending = (target == nil ? local : remote).remaining(inputs)
            total = inputs.count
            completed = total - pending.count
            for offset in stride(from: 0, to: pending.count, by: PurchaseMatchBatch.limit) {
                try validate()
                let batch = PurchaseMatchBatch(pairs: Array(pending[offset...].prefix(PurchaseMatchBatch.limit)))
                if let target {
                    let credential = try workspace.aiConnection.uploadCredential()
                    guard credential.id == target.credentialID, credential.endpoint == target.endpoint else {
                        throw CancellationError()
                    }
                    let matches = try await batch.cloud(model: target.model, credential: credential)
                    try validate()
                    try remote.accept(matches, for: batch)
                } else {
                    let matches = try await batch.localModel()
                    try validate()
                    try local.accept(matches, for: batch)
                }
                completed += batch.pairs.count
            }
        }
    }
}

struct PurchaseMatchingSection: View {
    let workspace: ReceiptWorkspace
    let run: PurchaseMatchingRun
    let preview: PurchaseOrganizationPreview
    let currentWallet: Bool
    let version: Int
    let dates: String
    @Binding var review: PurchaseGroupReview?
    @State private var approval: MatchDestination?
    @State private var confirming = false

    var body: some View {
        Section {
            if let pairs = run.candidates {
                LabeledContent("Possible matches", value: String(pairs.count))
                    .accessibilityIdentifier("purchaseMatchCount")
                if !pairs.isEmpty && !run.busy {
                    Button("Review groups") {
                        let records = workspace.organizationRecords(currentWallet: currentWallet)
                        review = PurchaseGroupReview(records: records, preview: preview, pairs: pairs,
                                                     local: run.local, cloud: run.remote)
                    }.accessibilityIdentifier("reviewPurchaseGroups")
                }
                if !run.uncertain.isEmpty {
                    LabeledContent("Distinct pairs to check", value: String(run.uncertain.count))
                    if SystemLanguageModel.default.isAvailable {
                        option("Apple Intelligence", progress: run.local, target: nil)
                    }
                    if !run.uploadable.isEmpty, let target = MatchDestination(workspace.aiConnection) {
                        option(target.title, progress: run.destination == target ? run.remote : .init(), target: target)
                    }
                }
            } else if !run.busy {
                Button("Find matches") {
                    run.find(records: workspace.organizationRecords(currentWallet: currentWallet), eligible: preview.lines)
                }.accessibilityIdentifier("findPurchaseMatches")
            }
            if run.busy {
                if run.total > 0 {
                    ProgressView(value: Double(run.completed), total: Double(run.total)) {
                        Text("Checked \(run.completed) of \(run.total)")
                    }
                } else { ProgressView("Finding matches") }
                Button("Cancel", role: .cancel) { run.cancel() }
            }
            if let message = run.message { Text(message).foregroundStyle(.secondary) }
        } footer: {
            if !run.uncertain.isEmpty {
                Text("AI checks are optional. Suggestions stay in this preview and don’t change purchase history.")
            }
        }
        .alert("Send item pairs?", isPresented: $confirming, presenting: approval) { target in
            Button("Send") { run.check(target, workspace: workspace, version: version) }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            let scope = currentWallet ? workspace.walletSummary.title : "All wallets including archived receipts"
            let pending = run.uploadable.count - (run.destination == target ? run.remote.decisions.count : 0)
            Text("\(target.title)\n\(scope) · \(dates)\n\(preview.eligibleReceipts) eligible receipts including \(preview.undatedEligible) undated.\n\nSend \(pending) remaining pairs with item names, codes, units, store aliases and temporary IDs. Item text may be sensitive. No photos, totals or full receipts. API charges may apply.")
        }
    }

    @ViewBuilder private func option(_ title: String, progress: PurchaseMatchProgress, target: MatchDestination?) -> some View {
        if !progress.decisions.isEmpty {
            LabeledContent(title, value: "\(progress.decisions.values.filter { $0 }.count) suggested")
        }
        if !run.busy && progress.decisions.count < (target == nil ? run.uncertain.count : run.uploadable.count) {
            Button("Check with \(title)") {
                if let target { approval = target; confirming = true }
                else { run.check(nil, workspace: workspace, version: version) }
            }
        }
    }
}
