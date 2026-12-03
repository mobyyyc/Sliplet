import SwiftUI
import UIKit

struct ReceiptSharedInboxView: View {
    @Bindable var workspace: ReceiptWorkspace
    let review: (UUID) -> Void
    let resume: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var discardID: UUID?

    var body: some View {
        NavigationStack {
            List {
                if workspace.hasPendingImport {
                    Section {
                        Button("Continue import", systemImage: "doc.viewfinder", action: resume)
                            .accessibilityIdentifier("resumeImportFromSharedInbox")
                    } footer: {
                        Text("Finish or discard your current import to open another photo.")
                    }
                }
                if workspace.sharedReceiptIDs.isEmpty {
                    ContentUnavailableView("No photos to review", systemImage: "tray")
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(Array(workspace.sharedReceiptIDs.enumerated()), id: \.element) { index, id in
                            row(id, number: index + 1)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("To review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .disabled(workspace.saving)
            .alert("Discard shared receipt?", isPresented: Binding(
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
                Text("You can share the image again from Photos or Files.")
            }
            .alert("Shared receipt", isPresented: Binding(
                get: { workspace.sharedReceiptError != nil },
                set: { if !$0 { workspace.sharedReceiptError = nil } }
            )) {
                Button("OK", role: .cancel) { workspace.sharedReceiptError = nil }
            } message: {
                Text(workspace.sharedReceiptError ?? "")
            }
        }
    }

    private func row(_ id: UUID, number: Int) -> some View {
        HStack(spacing: 12) {
            Button { review(id) } label: {
                HStack(spacing: 12) {
                    ReceiptSharedThumbnail(id: id)
                    Text("Shared receipt \(number)")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !workspace.hasPendingImport {
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(workspace.hasPendingImport)
            .accessibilityIdentifier("sharedInboxReceipt-\(number)")

            Menu {
                Button("Discard photo", systemImage: "trash", role: .destructive) { discardID = id }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Options for shared receipt \(number)")
        }
    }
}

private struct ReceiptSharedThumbnail: View {
    let id: UUID
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7).fill(.quaternary)
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .frame(width: 48, height: 56)
        .clipShape(.rect(cornerRadius: 7))
        .accessibilityHidden(true)
        .task(id: id) {
            let thumbnail = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let image = try? SharedReceiptInbox().thumbnail(id) else { return nil }
                return UIImage(cgImage: image)
            }.value
            if !Task.isCancelled { image = thumbnail }
        }
    }
}
