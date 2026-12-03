import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()

        let items = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        let images = items.filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
        let provider = images.count == 1 ? images.first : nil
        let host = UIHostingController(rootView: ShareReceiptView(
            canAdd: provider != nil,
            add: { [weak self] in
                guard self != nil, let provider else { throw ImportFailure.unsupportedImage }
                let bytes = try await Self.read(provider)
                try await Task.detached(priority: .userInitiated) {
                    try SharedReceiptInbox().add(bytes)
                }.value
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
    let canAdd: Bool
    let add: @MainActor () async throws -> Void
    let finish: @MainActor () -> Void
    @State private var adding = false
    @State private var added = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: added ? "checkmark.circle" : "tray.and.arrow.down")
                        .font(.largeTitle)
                        .accessibilityHidden(true)
                    Text(added ? "Added for review" : "Save for later")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(added ? "You can share another photo or review it later in Sliplet." : canAdd
                         ? "Keep this image on your device until you’re ready to read it."
                         : "Choose one receipt image in Photos or Files.")
                        .foregroundStyle(.secondary)
                    if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                    if canAdd && !added {
                        Button(action: addReceipt) {
                            if adding { ProgressView().accessibilityLabel("Adding receipt") }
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
        adding = true
        error = nil
        Task {
            defer { adding = false }
            do {
                try await add()
                added = true
            } catch {
                self.error = (error as? ImportFailure)?.message
                    ?? (error as? SharedReceiptInbox.Failure)?.errorDescription
                    ?? "Couldn’t add this receipt. Try again."
            }
        }
    }
}
