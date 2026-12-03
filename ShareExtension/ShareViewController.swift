import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()

        let items = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        let images = items.filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
        let host = UIHostingController(rootView: ShareReceiptView(
            photoCount: images.count,
            add: { [weak self] in
                guard self != nil, (1...SharedReceiptInbox.maximumCount).contains(images.count) else {
                    throw ImportFailure.unsupportedImage
                }
                if images.count == 1, let provider = images.first {
                    let bytes = try await Self.read(provider)
                    try await Task.detached(priority: .userInitiated) {
                        try SharedReceiptInbox().add(bytes)
                    }.value
                } else {
                    try await Self.addBatch(images)
                }
            },
            finish: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        ))
        addChild(host)
        view.addSubview(host.view)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.didMove(toParent: self)
    }

    private static func addBatch(_ providers: [NSItemProvider]) async throws {
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: directory) }

        var urls: [URL] = []
        var remainingBytes = SharedReceiptInbox.maximumBytes
        for (index, provider) in providers.enumerated() {
            try Task.checkCancellation()
            let bytes = try await read(provider)
            guard bytes.count <= remainingBytes else { throw SharedReceiptInbox.Failure.selectionTooLarge }
            let url = directory.appendingPathComponent(String(index))
            // Keep just one provider image in memory while the rest are staged.
            try await Task.detached(priority: .userInitiated) {
                try bytes.write(to: url, options: .completeFileProtection)
            }.value
            remainingBytes -= bytes.count
            urls.append(url)
        }

        try Task.checkCancellation()
        let photos = urls
        try await Task.detached(priority: .userInitiated) {
            try SharedReceiptInbox().addBatch(from: photos)
        }.value
    }

    private static func read(_ provider: NSItemProvider) async throws -> Data {
        let formats: [UTType] = [.jpeg, .png, .heic, .heif]
        let identifier = provider.registeredTypeIdentifiers.first { value in
            guard let type = UTType(value) else { return false }
            return formats.contains { type.conforms(to: $0) }
        } ?? UTType.image.identifier

        return try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: identifier) { url, _ in
                do {
                    guard let url else { throw ImportFailure.unavailableFile }
                    continuation.resume(returning: try SharedReceiptInbox.readImage(at: url))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

private struct ShareReceiptView: View {
    let photoCount: Int
    let add: @MainActor () async throws -> Void
    let finish: @MainActor () -> Void
    @State private var adding = false
    @State private var added = false
    @State private var error: String?

    private var canAdd: Bool {
        (1...SharedReceiptInbox.maximumCount).contains(photoCount)
    }

    private var title: LocalizedStringKey {
        if added { return photoCount == 1 ? "Added for review" : "Added \(photoCount) photos for review" }
        return canAdd && photoCount > 1 ? "Save \(photoCount) photos for later" : "Save for later"
    }

    private var detail: LocalizedStringKey {
        if added { return photoCount == 1 ? "Review this photo later in Sliplet." : "Review these photos later in Sliplet." }
        if !canAdd { return "Choose up to \(SharedReceiptInbox.maximumCount) receipt photos in Photos or Files." }
        return photoCount == 1
            ? "Keep this photo on your device until you’re ready to read it."
            : "Keep these photos on your device until you’re ready to read them."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: added ? "checkmark.circle" : "tray.and.arrow.down")
                        .font(.largeTitle)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(detail)
                        .foregroundStyle(.secondary)
                    if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                    if canAdd && !added {
                        Button(action: addReceipt) {
                            if adding {
                                ProgressView().accessibilityLabel(photoCount == 1 ? "Adding photo" : "Adding photos")
                            }
                            else { Text("Add for review") }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(adding)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Sliplet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(added ? "Done" : "Cancel", action: finish).disabled(adding)
                }
            }
        }
    }

    private func addReceipt() {
        guard canAdd, !adding, !added else { return }
        adding = true
        error = nil
        Task {
            defer { adding = false }
            do {
                try await add()
                added = true
            } catch {
                let message = (error as? ImportFailure)?.message
                    ?? (error as? SharedReceiptInbox.Failure)?.errorDescription
                    ?? "Couldn’t save the selection. Try again."
                self.error = photoCount == 1 ? message : message + " No photos from this share were added."
            }
        }
    }
}
