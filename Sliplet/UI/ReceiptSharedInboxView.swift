import SwiftUI
import UIKit

struct ReceiptSharedInboxView: View {
    @Bindable var workspace: ReceiptWorkspace
    let addition: SharedReceiptInbox.Addition?
    let review: (UUID) -> Void
    let resume: () -> Void
    let openDraft: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var discardID: UUID?
    @State private var preview: ReceiptPreview?

    private struct ReceiptPreview: Hashable {
        let id: UUID
        let number: Int
    }

    var body: some View {
        NavigationStack {
            inbox
                .navigationTitle("To review")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
                .navigationDestination(item: $preview) { photo in
                    ReceiptWaitingSourceView(inbox: workspace.sharedInbox, id: photo.id, number: photo.number)
                }
        }
        .disabled(workspace.saving)
        .alert("Discard waiting receipt?", isPresented: Binding(
            get: { discardID != nil },
            set: { if !$0 { discardID = nil } }
        ), presenting: discardID) { id in
            Button("Discard", role: .destructive) {
                discardID = nil
                Task { await workspace.discardSharedReceipt(id) }
            }
            .accessibilityIdentifier("discardFromSharedInboxConfirm")
            Button("Cancel", role: .cancel) { discardID = nil }
        } message: { _ in
            Text("You can add this receipt again from Photos or Files.")
        }
        .alert("Waiting receipts", isPresented: Binding(
            get: { workspace.sharedReceiptError != nil },
            set: { if !$0 { workspace.sharedReceiptError = nil } }
        )) {
            Button("OK", role: .cancel) { workspace.sharedReceiptError = nil }
        } message: {
            Text(workspace.sharedReceiptError ?? "")
        }
    }

    private var inbox: some View {
        List {
            if let addition, addition.duplicatesSkipped > 0 {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(addition.ids.isEmpty ? "No receipts added" : "\(addition.ids.count) added for review")
                                .font(.headline)
                            Text(addition.duplicatesSkipped == 1 ? "1 duplicate skipped" : "\(addition.duplicatesSkipped) duplicates skipped")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "doc.on.doc").foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("photoQueueAddition")
                }
            }
            if workspace.hasPendingImport {
                Section("In progress") {
                    Button(action: resume) {
                        HStack(spacing: 14) {
                            Image(systemName: "doc.viewfinder")
                                .font(.title3)
                                .foregroundStyle(.primary)
                                .frame(width: 54, height: 58)
                                .background(.quaternary, in: .rect(cornerRadius: 10))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(workspace.pendingImportTitle).font(.headline)
                                Text(workspace.quickRead == .queued ? "Photo kept on this iPhone. Review it before saving." : workspace.sharedReceiptIDs.isEmpty ? "Continue to review and save." : "Save or discard this import to review waiting receipts.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            chevron
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ReceiptRowPressStyle())
                    .accessibilityIdentifier("resumeImportFromSharedInbox")
                }
            }

            if workspace.reviewInboxCount == 0 {
                ContentUnavailableView("No receipts to review", systemImage: "tray")
                    .listRowBackground(Color.clear)
            } else if !workspace.sharedReceiptIDs.isEmpty {
                Section {
                    ForEach(Array(workspace.sharedReceiptIDs.enumerated()), id: \.element) { index, id in
                        row(id, number: index + 1)
                    }
                } header: {
                    Text(workspace.sharedReceiptIDs.count == 1 ? "1 receipt waiting" : "\(workspace.sharedReceiptIDs.count) receipts waiting")
                }
            }
            if !workspace.activeSavedDrafts.isEmpty {
                Section {
                    ForEach(workspace.activeSavedDrafts) { record in
                        Button { openDraft(record.id) } label: {
                            HStack {
                                ReceiptSummary(record: record, showsReviewStatus: false)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                chevron
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ReceiptRowPressStyle())
                        .accessibilityIdentifier("savedDraft-" + record.id.uuidString)
                    }
                } header: {
                    Text("Saved drafts")
                } footer: {
                    Text("Already saved across your wallets. Tap a draft to continue editing.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .animation(ReceiptAccessibility.reduceMotion(reduceMotion) ? nil : .easeInOut(duration: 0.22),
                   value: workspace.sharedReceiptIDs)
    }

    private var chevron: some View {
        Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    private func row(_ id: UUID, number: Int) -> some View {
        let inProgress = workspace.hasPendingImport
        let next = number == 1 && !inProgress
        return Button {
            if inProgress { preview = ReceiptPreview(id: id, number: number) }
            else { review(id) }
        } label: {
            HStack(spacing: 14) {
                ReceiptSharedThumbnail(inbox: workspace.sharedInbox, id: id, emphasized: next)
                VStack(alignment: .leading, spacing: 4) {
                    if next {
                        Text("Receipt \(number)").font(.headline)
                        Label("Next to review", systemImage: "arrow.right.circle").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    } else {
                        Text("Receipt \(number)").font(.body)
                        if inProgress {
                            Label("Preview only", systemImage: "eye").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 8)
                chevron
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ReceiptRowPressStyle())
        .accessibilityHint(inProgress ? "Opens a preview. Your current import stays open." : "Opens the receipt for review.")
        .accessibilityIdentifier("sharedInboxReceipt-\(number)")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Discard", systemImage: "trash") { discardID = id }.tint(.red)
        }
        .contextMenu {
            Button("Discard receipt", systemImage: "trash", role: .destructive) { discardID = id }
        }
    }
}

private struct ReceiptSharedThumbnail: View {
    let inbox: SharedReceiptInbox
    let id: UUID
    let emphasized: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.quaternary)
            if let image {
                Image(uiImage: image)
                    .resizable().scaledToFit()
                    .padding(4)
                    .transition(.opacity)
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .frame(width: emphasized ? 68 : 54, height: emphasized ? 80 : 58)
        .clipShape(.rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(emphasized ? 0.38 : 0.1)) }
        .accessibilityHidden(true)
        .task(id: id) {
            let thumbnail = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let image = try? inbox.thumbnail(id) else { return nil }
                return UIImage(cgImage: image)
            }.value
            guard !Task.isCancelled else { return }
            withAnimation(ReceiptAccessibility.reduceMotion(reduceMotion) ? nil : .easeOut(duration: 0.16)) {
                image = thumbnail
            }
        }
    }
}

private struct ReceiptWaitingSourceView: View {
    let inbox: SharedReceiptInbox
    let id: UUID
    let number: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bytes: Data?
    @State private var unavailable = false
    @State private var zoomTarget = UUID()

    var body: some View {
        Group {
            if let bytes, ReceiptPDFSource.hasHeader(bytes) {
                ReceiptOriginalPDF(bytes: bytes)
            } else if let bytes {
                VStack(spacing: 12) {
                    ZoomReceiptImage(bytes: bytes, boxes: [], reduceMotion: ReceiptAccessibility.reduceMotion(reduceMotion),
                                     zoomTarget: zoomTarget, rasterID: "waitingReceiptPreview", sharePreviewMode: .fit)
                    ReceiptSourceZoomControls(target: zoomTarget, prefix: "waitingReceiptPreview")
                }
                .padding(.bottom, 12)
            } else if unavailable {
                ContentUnavailableView("Receipt unavailable", systemImage: "photo.badge.exclamationmark")
            } else {
                ProgressView("Opening receipt")
            }
        }
        .navigationTitle("Receipt \(number)")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) {
            let photo = await Task.detached(priority: .userInitiated) { try? inbox.read(id) }.value
            guard !Task.isCancelled else { return }
            bytes = photo
            unavailable = photo == nil
        }
    }
}
