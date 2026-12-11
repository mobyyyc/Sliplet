import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()

        let items = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        let receipts = items.compactMap { provider in
            Self.fileType(for: provider).map { (provider, $0) }
        }
        let count = receipts.count == items.count ? receipts.count : 0
        let host = UIHostingController(rootView: ShareReceiptView(
            receiptCount: count,
            add: {
                guard (1...SharedReceiptInbox.maximumCount).contains(count) else {
                    throw ImportFailure.unavailableFile
                }
                if count == 1 {
                    let bytes = try await Self.read(receipts[0].0, identifier: receipts[0].1)
                    return try await Task.detached(priority: .userInitiated) {
                        try SharedReceiptInbox().add(bytes)
                    }.value
                }
                return try await SharedReceiptInbox().addSelection(count: count) { index in
                    try await Self.read(receipts[index].0, identifier: receipts[index].1)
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

    private static func fileType(for provider: NSItemProvider) -> String? {
        if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) { return UTType.pdf.identifier }
        let formats: [UTType] = [.jpeg, .png, .heic, .heif]
        let preferred = provider.registeredTypeIdentifiers.first { value in
            guard let type = UTType(value) else { return false }
            return formats.contains { type.conforms(to: $0) }
        }
        if let preferred { return preferred }
        return provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) ? UTType.image.identifier : nil
    }

    private static func read(_ provider: NSItemProvider, identifier: String) async throws -> Data {
        return try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: identifier) { url, _ in
                do {
                    guard let url else { throw ImportFailure.unavailableFile }
                    continuation.resume(returning: try SharedReceiptInbox.readFile(at: url))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

private struct ShareReceiptView: View {
    let receiptCount: Int
    let add: @MainActor () async throws -> SharedReceiptInbox.Addition
    let finish: @MainActor () -> Void
    @State private var adding = false
    @State private var addition: SharedReceiptInbox.Addition?
    @State private var error: String?

    private var canAdd: Bool {
        (1...SharedReceiptInbox.maximumCount).contains(receiptCount)
    }

    private var title: LocalizedStringKey {
        if let addition {
            if addition.ids.isEmpty { return "Already waiting for review" }
            if addition.ids.count == 1 { return "Added for review" }
            return "Added \(addition.ids.count) receipts for review"
        }
        return canAdd && receiptCount > 1 ? "Save \(receiptCount) receipts for later" : "Save for later"
    }

    private var detail: LocalizedStringKey {
        if let addition {
            if addition.duplicatesSkipped > 0 {
                return addition.duplicatesSkipped == 1 ? "1 duplicate skipped." : "\(addition.duplicatesSkipped) duplicates skipped."
            }
            return receiptCount == 1 ? "Review this receipt later in Sliplet." : "Review these receipts later in Sliplet."
        }
        if !canAdd { return "Choose up to \(SharedReceiptInbox.maximumCount) receipt images or single-page PDFs." }
        return receiptCount == 1
            ? "Keep this receipt on your device until you’re ready to read it."
            : "Keep these receipts on your device until you’re ready to read them."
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
                                ProgressView().accessibilityLabel(receiptCount == 1 ? "Adding receipt" : "Adding receipts")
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
                self.error = receiptCount == 1 ? message : message + " No receipts from this share were added."
            }
        }
    }
}
