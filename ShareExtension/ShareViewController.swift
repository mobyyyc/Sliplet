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
                    return try await Task.detached(priority: .userInitiated) {
                        try SharedReceiptInbox().add(bytes)
                    }.value
                } else {
                    return try await SharedReceiptInbox().addPhotoSelection(count: images.count) {
                        try await Self.read(images[$0])
                    }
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
    let add: @MainActor () async throws -> SharedReceiptInbox.Addition
    let finish: @MainActor () -> Void
    @State private var adding = false
    @State private var addition: SharedReceiptInbox.Addition?
    @State private var error: String?

    private var canAdd: Bool {
        (1...SharedReceiptInbox.maximumCount).contains(photoCount)
    }

    private var title: LocalizedStringKey {
        if let addition {
            if addition.ids.isEmpty { return "Already waiting for review" }
            if addition.ids.count == 1 { return "Added for review" }
            return "Added \(addition.ids.count) photos for review"
        }
        return canAdd && photoCount > 1 ? "Save \(photoCount) photos for later" : "Save for later"
    }

    private var detail: LocalizedStringKey {
        if let addition {
            if addition.duplicatesSkipped > 0 {
                return addition.duplicatesSkipped == 1 ? "1 duplicate skipped." : "\(addition.duplicatesSkipped) duplicates skipped."
            }
            return photoCount == 1 ? "Review this photo later in Sliplet." : "Review these photos later in Sliplet."
        }
        if !canAdd { return "Choose up to \(SharedReceiptInbox.maximumCount) receipt photos in Photos or Files." }
        return photoCount == 1
            ? "Keep this photo on your device until you’re ready to read it."
            : "Keep these photos on your device until you’re ready to read them."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: addition != nil ? "checkmark.circle" : "tray.and.arrow.down")
                        .font(.largeTitle)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(detail)
                        .foregroundStyle(.secondary)
                    if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                    if canAdd && addition == nil {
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
                    Button(addition != nil ? "Done" : "Cancel", action: finish).disabled(adding)
                }
            }
        }
    }

    private func addReceipt() {
        guard canAdd, !adding, addition == nil else { return }
        adding = true
        error = nil
        Task {
            defer { adding = false }
            do {
                addition = try await add()
            } catch {
                let message = (error as? ImportFailure)?.message
                    ?? (error as? SharedReceiptInbox.Failure)?.errorDescription
                    ?? "Couldn’t save the selection. Try again."
                self.error = photoCount == 1 ? message : message + " No photos from this share were added."
            }
        }
    }
}
