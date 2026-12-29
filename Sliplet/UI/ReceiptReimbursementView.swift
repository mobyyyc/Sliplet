import SwiftUI
import PDFKit

struct ReceiptExportLabel: View {
    var body: some View {
        Label("Export", systemImage: "square.and.arrow.up")
            .accessibilityHint("Preview the expense report and original receipts before saving.")
    }
}

struct ReceiptReimbursementView: View {
    @Bindable var workspace: ReceiptWorkspace
    let report: ReceiptReimbursement
    @State private var task: Task<Void, Never>?
    @State private var operation: ReceiptOperationPermit?
    @State private var file: ReceiptReimbursementArchive?
    @State private var presentingExport = false
    @State private var showingDestination = false
    @State private var message: String?
    @State private var pdf = false
    @State private var preview: PDFDocument?

    var body: some View {
        Group {
            if !workspace.active || workspace.privacyCovered {
                ReceiptLockScreen()
            } else if report.rows.isEmpty {
                ContentUnavailableView("No receipts match", systemImage: "tray",
                    description: Text("Change the filters to include receipts in this export."))
            } else {
                Form {
                    if let message {
                        Section { Text(message).accessibilityIdentifier("reimbursementMessage") }
                    }
                    Picker("Format", selection: $pdf) {
                        Text("ZIP + CSV").tag(false)
                        Text("Combined PDF").tag(true)
                    }.pickerStyle(.segmented).disabled(operation != nil || file != nil)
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
                        Text(pdf ? "Includes a printable copy of each original. All visible details will be included."
                             : "Includes Expenses.csv and the original receipts. Anyone with the ZIP can open these files.")
                    }
                    Section("Receipts") {
                        ForEach(report.rows) { row in
                            LabeledContent {
                                if let total = row.total {
                                    Text(PurchasePresentation.price(total)).monospacedDigit()
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(row.merchant ?? String(localized: "Merchant missing"))
                                    Text(PurchasePresentation.date(row.date)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                }
                .labeledContentStyle(ReceiptAdaptiveLabeledContentStyle())
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    if operation != nil {
                        VStack(spacing: 10) {
                            ProgressView(pdf ? "Preparing PDF" : "Preparing ZIP")
                            Button("Cancel", action: cancel).buttonStyle(ReceiptSecondaryStyle())
                        }
                        .modifier(ReceiptActionBarLayout())
                    } else {
                        Button(pdf ? "Preview PDF" : "Save ZIP", systemImage: pdf ? "doc.richtext" : "square.and.arrow.down", action: prepare)
                            .buttonStyle(ReceiptProminentStyle())
                            .disabled(file != nil)
                            .accessibilityIdentifier(pdf ? "previewReimbursementPDF" : "saveReimbursementZIP")
                            .modifier(ReceiptActionBarLayout())
                    }
                }
            }
        }
        .navigationTitle("Reimbursement package").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $presentingExport, onDismiss: { if pdf { cancel() } }) {
            if let preview, let file, workspace.active && !workspace.privacyCovered {
                NavigationStack {
                    ReceiptPDFPreview(document: preview)
                        .navigationTitle("Combined PDF").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { cancel() } }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Save PDF") { showingDestination = true }
                                    .accessibilityIdentifier("saveReimbursementPDF")
                            }
                        }
                        .sheet(isPresented: $showingDestination) {
                            ReceiptFilesExporter(url: file.url) { saved in
                                guard self.file === file else { return }
                                showingDestination = false
                                if saved { cancel(); message = "PDF saved." }
                            }
                        }
                }
            } else if let file, !pdf, workspace.active && !workspace.privacyCovered {
                ReceiptFilesExporter(url: file.url) { saved in
                    guard self.file === file else { return }
                    cancel()
                    if saved { message = "Reimbursement package saved." }
                }
            }
        }
        .onChange(of: pdf) { _, _ in message = nil }
        .onChange(of: workspace.sessionID) { _, _ in cancel(); message = nil }
        .onDisappear { if file == nil { cancel() } }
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
                let prepared = try await workspace.prepareReimbursement(report, pdf: pdf, permit: permit)
                guard operation === permit, !Task.isCancelled else { return }
                guard workspace.active, !workspace.privacyCovered else { return }
                if pdf {
                    guard let document = PDFDocument(url: prepared.url) else { throw ImportFailure.unsupportedPDF }
                    file = prepared
                    preview = document
                } else {
                    file = prepared
                }
                presentingExport = true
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
        presentingExport = false
        showingDestination = false
        preview = nil
        file?.discard()
        file = nil
    }
}
