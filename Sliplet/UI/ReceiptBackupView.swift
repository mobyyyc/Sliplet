import SwiftUI
import UniformTypeIdentifiers
import UIKit

enum ReceiptBackupMode: String, Identifiable {
    case export, restore, verify
    var writesFile: Bool { self == .export || isEvaluation }
    #if DEBUG || SLIPLET_EVALUATION
    case evaluation
    #endif
    var id: String { rawValue }
    var isEvaluation: Bool {
        #if DEBUG || SLIPLET_EVALUATION
        self == .evaluation
        #else
        false
        #endif
    }
}
struct ReceiptBackupSettingsView: View {
    let workspace: ReceiptWorkspace
    @Binding var mode: ReceiptBackupMode?

    var body: some View {
        Form {
            Section {
                if let status = workspace.backupStatus {
                    if let history = status.history {
                        LabeledContent("Last export", value: history.exportedAt.formatted(date: .abbreviated, time: .shortened))
                        LabeledContent("Verified", value: history.verifiedAt?.formatted(date: .abbreviated, time: .shortened) ?? "Not yet")
                        if status.changed {
                            Label("Changes since export", systemImage: "clock.arrow.circlepath")
                                .accessibilityIdentifier("backupChanges")
                        }
                    } else {
                        Text("No export recorded on this device").foregroundStyle(.secondary)
                    }
                } else if workspace.backupStatusFailed {
                    Text("Backup history unavailable")
                } else {
                    ProgressView("Checking backup history…")
                }
            } footer: {
                Text("These dates describe the last export. A file can be moved or deleted in Files.")
            }
            Section {
                Button { mode = .export } label: {
                    SlipSettingsRow(title: "Export backup", symbol: "square.and.arrow.up",
                                    detail: "Save a password-protected copy to Files.")
                }.accessibilityIdentifier("exportBackup")
                Button { mode = .verify } label: {
                    SlipSettingsRow(title: "Verify backup", symbol: "checkmark.shield",
                                    detail: "Check a file without restoring it.")
                }.accessibilityIdentifier("verifyBackup")
                Button { mode = .restore } label: {
                    SlipSettingsRow(title: "Restore from backup", symbol: "square.and.arrow.down",
                                    detail: "Preview missing data and add it without replacing existing records.")
                }.accessibilityIdentifier("restoreBackup")
            } footer: {
                Text("Export before changing devices or deleting Sliplet. Keep your password safe. You’ll need it to restore.")
            }
            #if DEBUG || SLIPLET_EVALUATION
            Section("Developer") {
                Button { mode = .evaluation } label: {
                    SlipSettingsRow(title: "Export recognition data", symbol: "doc.text.magnifyingglass",
                                    detail: "Originals and current labels only. Cannot restore a wallet.")
                }.accessibilityIdentifier("exportRecognitionData")
            }
            #endif
        }
        .task(id: mode) { if mode == nil { await workspace.refreshBackupStatus() } }
        .navigationTitle("Encrypted backups")
        .navigationBarTitleDisplayMode(.inline)
    }
}
struct ReceiptBackupView: View {
    @Bindable var workspace: ReceiptWorkspace
    let mode: ReceiptBackupMode
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmation = ""
    @State private var selectingFile = false
    @State private var exportingFile = false
    @State private var selectionPassword = ""
    @State private var localMessage: String?
    private var passwordValid: Bool { password.count >= 12 && password.utf8.count <= 1_024 }
    private var passwordFeedback: String? {
        if !password.isEmpty && password.count < 12 { return String(localized: "Use at least 12 characters.") }
        if password.utf8.count > 1_024 { return String(localized: "This password is too long. Use a shorter password.") }
        if mode.writesFile && !confirmation.isEmpty && password != confirmation { return String(localized: "Passwords don’t match.") }
        return nil
    }
    var body: some View {
        let exportSession = workspace.sessionID
        let exportedURL = workspace.backupExportURL
        NavigationStack {
            Form {
                if workspace.privacyCovered {
                    Section { Label("Return after unlocking to continue.", systemImage: "lock") }
                } else {
                    if !workspace.backupBusy, let message = localMessage ?? workspace.backupMessage {
                        Section { Text(message).accessibilityIdentifier("backupMessage") }
                    }
                    if mode == .export && !workspace.backupBusy {
                        let waiting = workspace.sharedReceiptIDs.count + (workspace.hasPendingImport ? 1 : 0)
                        let edits = workspace.backupStatus?.unfinishedEdits ?? 0
                        if waiting + edits + workspace.recentlyDeleted.count > 0 || workspace.sharedReceiptError != nil || workspace.backupStatusFailed {
                            Section("Not included") {
                                if !workspace.recentlyDeleted.isEmpty {
                                    Text("Recently Deleted: \(workspace.recentlyDeleted.count). Restore these receipts first to include them.")
                                }
                                if waiting > 0 { Text("Pending imports: \(waiting)") }
                                if edits > 0 { Text("Unfinished edits: \(edits)") }
                                if workspace.sharedReceiptError != nil || workspace.backupStatusFailed {
                                    Text("Some unfinished work could not be counted.")
                                }
                                if waiting + edits > 0 {
                                    Text("Return to Wallet to review pending items and save drafts before exporting.")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if workspace.backupBusy {
                        Section {
                            if let progress = workspace.backupProgress {
                                BackupProgressRow(progress: progress)
                            } else {
                                ProgressView("Preparing backup…")
                            }
                        } footer: {
                            Text("Keep Sliplet open. Backups with large originals can take a few minutes.")
                        }
                    } else if let preview = workspace.backupPreview {
                        Section("Restore preview") {
                            if preview.total > 0 || (preview.shopping == nil && preview.wallets == nil) {
                                LabeledContent("Receipts in backup", value: "\(preview.total)")
                                LabeledContent("New receipts", value: "\(preview.added)")
                                LabeledContent("Existing receipts skipped", value: "\(preview.skipped)")
                                LabeledContent("Differing versions skipped", value: "\(preview.conflicts)")
                            }
                            if let shopping = preview.shopping {
                                LabeledContent("Shopping items in backup", value: "\(shopping.total)")
                                LabeledContent("New shopping items", value: "\(shopping.added)")
                                    .accessibilityIdentifier("newShoppingItems")
                                LabeledContent("Existing shopping items skipped", value: "\(shopping.skipped)")
                            }
                            if let wallets = preview.wallets {
                                LabeledContent("Custom wallets in backup", value: "\(wallets.total)")
                                LabeledContent("New custom wallets", value: "\(wallets.added)")
                                LabeledContent("Existing custom wallets skipped", value: "\(wallets.skipped)")
                                if wallets.skippedAssignments > 0 {
                                    LabeledContent("Assignments with conflicting receipts skipped", value: "\(wallets.skippedAssignments)")
                                }
                            }
                            if !preview.returns.isEmpty {
                                LabeledContent("Return dates to restore", value: "\(preview.returns.count)")
                                LabeledContent("Already handled", value: "\(preview.returns.values.count(where: \.isHandled))")
                                Text("Notifications stay off for restored returns.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Text("Restore adds missing data and keeps your existing records and preferences. A custom wallet is skipped if its name or ID already exists.")
                                .font(.footnote).foregroundStyle(.secondary)
                            Button(restoreTitle(preview)) { workspace.confirmBackupRestore() }
                                .buttonStyle(ReceiptProminentStyle())
                                .disabled(!preview.hasAdditions || workspace.backupBusy).accessibilityIdentifier("confirmBackupRestore")
                        }
                    } else {
                        Section {
                            SecureField("Backup password", text: $password).textContentType(mode.writesFile ? .newPassword : .password)
                                .accessibilityIdentifier("backupPassword")
                            if mode.writesFile {
                                SecureField("Confirm password", text: $confirmation).textContentType(.newPassword)
                                    .accessibilityIdentifier("backupPasswordConfirmation")
                            }
                            if let feedback = passwordFeedback {
                                Label(feedback, systemImage: "exclamationmark.circle")
                                    .font(.footnote).foregroundStyle(.secondary)
                                    .accessibilityIdentifier("backupPasswordFeedback")
                            }
                        } header: { Text(mode.writesFile ? "Choose a backup password" : "Enter the backup password") } footer: {
                            Text("Use at least 12 characters. Keep the password separately: a forgotten backup password cannot be recovered. Sliplet does not save it.")
                        }
                        Section {
                            #if DEBUG
                            if !mode.writesFile && SyntheticNativePreview.enabled && ProcessInfo.processInfo.arguments.contains("--p205-backup-fixture") {
                                Button("Use fictional test file") { workspace.prepareFictionalBackupForNativeCheck(verifyOnly: mode == .verify) }
                                    .accessibilityIdentifier("useFictionalBackup")
                            }
                            #endif
                            if mode.writesFile {
                                Button("Choose where to save") {
                                    workspace.beginBackupExport(password: password, mode: mode); clearPasswords()
                                }.buttonStyle(ReceiptProminentStyle())
                                    .disabled(!passwordValid || password != confirmation || workspace.backupBusy)
                                    .accessibilityIdentifier("chooseBackupDestination")
                            } else {
                                Button("Choose backup file") {
                                    selectionPassword = password; password = ""; selectingFile = true
                                }.buttonStyle(ReceiptSecondaryStyle())
                                    .disabled(!passwordValid || workspace.backupBusy).accessibilityIdentifier("chooseBackupFile")
                            }
                        } footer: {
                            if mode.isEvaluation {
                                Text("Encrypted .slipleteval file for local testing. Includes every original, current receipt fields and review status, including drafts. No edit history or wallet settings. This is not a backup.")
                            } else if mode == .verify {
                                Text("Checks the full archive and its originals. No receipts will be added or changed.")
                            } else {
                                Text(mode.writesFile ? "Includes saved receipts and drafts, originals, edits, splits, item notes, warranties, returns, custom wallets and your Shopping List. Pending imports and unfinished edits stay here. Restore keeps local preferences and leaves restored reminders off." : "Choose one .slipletbackup file in Files to preview the receipts, wallets, and shopping items it can add.")
                            }
                        }
                    }
                }
            }
            .task { if mode == .export { await workspace.refreshBackupStatus() } }
            .labeledContentStyle(ReceiptAdaptiveLabeledContentStyle(alignment: .center))
            .slipEditorScrolling()
            .navigationTitle(mode.isEvaluation ? "Recognition data" : mode.writesFile ? "Export backup" : mode == .verify ? "Verify backup" : "Restore backup").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button("Close") { clearPasswords(); workspace.cancelBackup(); dismiss() }.accessibilityIdentifier("closeBackup")
            } }
            .sheet(isPresented: $selectingFile, onDismiss: { selectionPassword = "" }) {
                ReceiptBackupFileImporter(password: selectionPassword, sessionID: workspace.sessionID) { result, selectedPassword, pickerSession in
                    guard workspace.active, workspace.sessionID == pickerSession else { return }
                    // The picker coordinator captured this secret at presentation. Parent dismissal
                    // may clear State before the delegate callback, without breaking file selection.
                    selectionPassword = ""; selectingFile = false
                    switch result {
                    case .success(let files):
                        guard files.count == 1, let file = files.first else { localMessage = "Choose one backup file."; return }
                        localMessage = nil; workspace.prepareBackupRestore(url: file, password: selectedPassword, verifyOnly: mode == .verify)
                    case .failure:
                        localMessage = "File selection cancelled or unavailable. Your wallet has not changed."
                    }
                }
            }
            .sheet(isPresented: Binding(get: { exportingFile && workspace.sessionID == exportSession }, set: { presented in
                guard !presented, workspace.active, workspace.sessionID == exportSession,
                      let exportedURL, workspace.backupExportURL == exportedURL else { return }
                // Native save dismisses before its delegate result. Stop presentation now;
                // the guarded delegate (or coordinator release after a swipe) owns cleanup.
                exportingFile = false
            })) {
                if let url = exportedURL {
                    ReceiptFilesExporter(url: url) { saved in
                        guard workspace.active, workspace.sessionID == exportSession, workspace.backupExportURL == url else { return }
                        workspace.finishBackupExport(saved: saved, mode: mode)
                    }
                }
            }
            .onChange(of: workspace.backupExportURL) { _, url in exportingFile = url != nil }
            .onChange(of: workspace.active) { _, active in
                if !active { selectingFile = false; exportingFile = false; clearPasswords(); dismiss() }
            }
            .onDisappear { if !selectingFile && workspace.backupExportURL == nil { clearPasswords() } }
        }.tint(.primary)
    }
    private func restoreTitle(_ preview: ReceiptBackupPreview) -> String {
        if let wallets = preview.wallets, wallets.added > 0 {
            if preview.added > 0 || (preview.shopping?.added ?? 0) > 0 { return String(localized: "Restore new data") }
            return "Add \(wallets.added) \(wallets.added == 1 ? "wallet" : "wallets")"
        }
        if let shopping = preview.shopping, shopping.added > 0 {
            if preview.added > 0 { return String(localized: "Add receipts and shopping items") }
            return "Add \(shopping.added) \(shopping.added == 1 ? "shopping item" : "shopping items")"
        }
        return "Add \(preview.added) \(preview.added == 1 ? "receipt" : "receipts")"
    }

    private func clearPasswords() { password = ""; confirmation = ""; selectionPassword = "" }
}
private struct BackupProgressRow: View {
    let progress: ReceiptBackupProgress

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            let step = progress.snapshot
            if step.total > 0 {
                ProgressView(value: Double(step.completed), total: Double(step.total)) {
                    Text(step.phase.rawValue)
                } currentValueLabel: {
                    if step.phase == .copying {
                        Text("\(step.completed.formatted(.byteCount(style: .file))) of \(step.total.formatted(.byteCount(style: .file)))")
                    } else {
                        Text("\(step.completed) of \(step.total)")
                    }
                }
                .monospacedDigit()
            } else {
                ProgressView(step.phase.rawValue)
            }
        }
        .accessibilityIdentifier("backupProgress")
    }
}

/// Uses the system Files exporter without loading the complete staged file into memory.
struct ReceiptFilesExporter: UIViewControllerRepresentable {
    let url: URL
    let completion: @MainActor (Bool) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator; return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completion: @MainActor (Bool) -> Void
        init(completion: @escaping @MainActor (Bool) -> Void) { self.completion = completion }
        deinit {
            // A native swipe can dismiss without invoking the document delegate. After native
            // references release, cancel only if the captured session/file is still pending.
            // A preceding successful result already cleared that identity and ignores this.
            let callback = completion
            Task { @MainActor in callback(false) }
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { completion(false) }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { completion(!urls.isEmpty) }
    }
}

/// An explicit selection/cancel callback owns password disposal, independently of presentation bindings.
struct ReceiptBackupFileImporter: UIViewControllerRepresentable {
    let password: String
    let sessionID: UUID
    let completion: (Result<[URL], Error>, String, UUID) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(password: password, sessionID: sessionID, completion: completion) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: false)
        picker.allowsMultipleSelection = false; picker.delegate = context.coordinator; return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private var password: String
        private let sessionID: UUID
        let completion: (Result<[URL], Error>, String, UUID) -> Void
        init(password: String, sessionID: UUID, completion: @escaping (Result<[URL], Error>, String, UUID) -> Void) {
            self.password = password; self.sessionID = sessionID; self.completion = completion
        }
        // An unselected secret is released with this coordinator after native swipe dismissal.
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            password = ""; completion(.failure(CancellationError()), "", sessionID)
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let selectedPassword = password; password = ""
            completion(.success(urls), selectedPassword, sessionID)
        }
    }
}
