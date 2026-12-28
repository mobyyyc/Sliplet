import SwiftUI

struct ReceiptExportLabel: View {
    var body: some View {
        Label("Export ZIP", systemImage: "doc.zipper")
            .accessibilityHint("Preview the expense report and original receipts before saving.")
    }
}

struct ReceiptReimbursementView: View {
    @Bindable var workspace: ReceiptWorkspace
    let report: ReceiptReimbursement
    @State private var task: Task<Void, Never>?
    @State private var operation: ReceiptOperationPermit?
    @State private var file: ReceiptReimbursementArchive?
    @State private var showingDestination = false
    @State private var message: String?

    var body: some View {
        Group {
            if !workspace.active || workspace.privacyCovered {
                ReceiptLockScreen()
            } else if report.rows.isEmpty {
                ContentUnavailableView("No receipts match", systemImage: "tray",
                    description: Text("Change the filters to include receipts in this export."))
            } else {
                Form {
                    Section {
                        if let tag = report.tag { LabeledContent("Tag", value: tag) }
                        LabeledContent("Receipts", value: "\(report.rows.count)")
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Receipts")
                            .accessibilityValue("\(report.rows.count)")
                            .accessibilityIdentifier("reimbursementCount")
                        ForEach(report.totals) { total in
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Recorded total").font(.subheadline).foregroundStyle(.secondary)
                                Text(total.formatted).font(.title2.weight(.semibold).monospacedDigit())
                            }.padding(.vertical, 4).accessibilityElement(children: .combine)
                        }
                        if report.missingTotal > 0 { LabeledContent("Missing total", value: "\(report.missingTotal)") }
                        if report.needsReview > 0 { LabeledContent("Needs review", value: "\(report.needsReview)") }
                    } header: {
                        Text("Package")
                    } footer: {
                        Text("Includes Expenses.csv and the original receipts. Anyone with the ZIP can open these files.")
                    }
                    Section("Receipts") {
                        ForEach(report.rows) { row in
                            LabeledContent {
                                if let total = row.total {
                                    Text(PurchasePresentation.price(total)).monospacedDigit()
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(row.merchant ?? "Merchant missing")
                                    Text(PurchasePresentation.date(row.date)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if let message {
                        Section { Text(message).accessibilityIdentifier("reimbursementMessage") }
                    }
                }
                .labeledContentStyle(ReceiptAdaptiveLabeledContentStyle())
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    if operation != nil {
                        VStack(spacing: 10) {
                            ProgressView("Preparing ZIP")
                            Button("Cancel", action: cancel).buttonStyle(ReceiptSecondaryStyle())
                        }
                        .modifier(ReceiptActionBarLayout())
                    } else {
                        Button("Save ZIP", systemImage: "square.and.arrow.down", action: prepare)
                            .buttonStyle(ReceiptProminentStyle())
                            .disabled(file != nil)
                            .accessibilityIdentifier("saveReimbursementZIP")
                            .modifier(ReceiptActionBarLayout())
                    }
                }
            }
        }
        .navigationTitle("Reimbursement package").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingDestination) {
            if let file {
                ReceiptFilesExporter(url: file.url) { saved in
                    guard self.file === file else { return }
                    cancel()
                    if saved { message = "Reimbursement package saved." }
                }
            }
        }
        .onChange(of: workspace.sessionID) { _, _ in cancel(); message = nil }
        .onDisappear { if !showingDestination { cancel() } }
    }

    private func prepare() {
        guard operation == nil, file == nil else { return }
        message = nil
        let permit = ReceiptOperationPermit()
        operation = permit
        task = Task {
            defer {
                if operation === permit { operation = nil; task = nil }
            }
            do {
                let prepared = try await workspace.prepareReimbursement(report, permit: permit)
                guard operation === permit, !Task.isCancelled else { return }
                file = prepared
                showingDestination = true
            } catch is CancellationError {
            } catch {
                guard operation === permit else { return }
                if error as? ReceiptStoreError == .editConflict {
                    message = "A receipt changed. Go back and preview the package again."
                } else {
                    message = "Couldn’t prepare this package. Check that the originals are available and there’s storage space."
                }
            }
        }
    }

    private func cancel() {
        operation?.revoke()
        operation = nil
        task?.cancel()
        task = nil
        showingDestination = false
        file?.discard()
        file = nil
    }
}
