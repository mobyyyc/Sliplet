import SwiftUI
import UIKit

struct ReceiptSharedInboxView: View {
    @Bindable var workspace: ReceiptWorkspace
    let addition: SharedReceiptInbox.Addition?
    let review: (UUID) -> Void
    let resume: () -> Void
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
                .navigationTitle("Waiting receipts")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
                .navigationDestination(item: $preview) { photo in
                    ReceiptWaitingSourceView(id: photo.id, number: photo.number)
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
                                Text("Continue import").font(.headline)
                                Text("Finish or discard this import before starting another.")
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

            if workspace.sharedReceiptIDs.isEmpty {
                ContentUnavailableView("No receipts to review", systemImage: "tray")
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(Array(workspace.sharedReceiptIDs.enumerated()), id: \.element) { index, id in
                        row(id, number: index + 1)
                    }
                } header: {
                    Text(workspace.sharedReceiptIDs.count == 1 ? "1 receipt waiting" : "\(workspace.sharedReceiptIDs.count) receipts waiting")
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
                ReceiptSharedThumbnail(id: id, emphasized: next)
                VStack(alignment: .leading, spacing: 4) {
                    if next {
                        Text("Receipt \(number)").font(.headline)
                        Text("Next to review").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text("Receipt \(number)").font(.body)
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
        .accessibilityHidden(true)
        .task(id: id) {
            let thumbnail = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let image = try? SharedReceiptInbox().thumbnail(id) else { return nil }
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
            let photo = await Task.detached(priority: .userInitiated) { try? SharedReceiptInbox().read(id) }.value
            guard !Task.isCancelled else { return }
            bytes = photo
            unavailable = photo == nil
        }
    }
}
