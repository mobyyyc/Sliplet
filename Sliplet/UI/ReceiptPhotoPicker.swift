import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// System out-of-process picker. Only selected images are made available.
struct ReceiptPhotoPicker: UIViewControllerRepresentable {
    let selectionLimit: Int
    let selected: ([PhotoImageLoader]) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(selected: selected) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .images
        configuration.selectionLimit = selectionLimit
        if selectionLimit > 1 { configuration.selection = .ordered }
        configuration.preferredAssetRepresentationMode = .current
        let controller = PHPickerViewController(configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}
    @MainActor final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let selected: ([PhotoImageLoader]) -> Void
        init(selected: @escaping ([PhotoImageLoader]) -> Void) { self.selected = selected }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            selected(results.map { PhotoImageLoader(provider: $0.itemProvider) })
        }
    }
}

/// NSItemProvider/Progress are guarded across cancellation and callback queues.
final class PhotoImageLoader: @unchecked Sendable {
    private let provider: NSItemProvider
    private let lock = NSLock()
    private var progress: Progress?
    private var cancelled = false
    init(provider: NSItemProvider) { self.provider = provider }
    func cancel() {
        lock.lock(); cancelled = true; let progress = progress; lock.unlock()
        progress?.cancel()
    }
    func load(boundedFile: Bool = false) async throws -> Data {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let supported = provider.registeredTypeIdentifiers.first { identifier in
                guard let type = UTType(identifier), let mime = type.preferredMIMEType else { return false }
                return ["image/png", "image/jpeg", "image/heic", "image/heif"].contains(mime)
            }
            guard let supported else { throw ImportFailure.unsupportedImage }
            return try await withCheckedThrowingContinuation { continuation in
                let progress: Progress
                if boundedFile {
                    progress = provider.loadFileRepresentation(forTypeIdentifier: supported) { url, _ in
                        do {
                            guard let url else { throw ImportFailure.unavailableFile }
                            continuation.resume(returning: try SharedReceiptInbox.readImage(at: url))
                        } catch { continuation.resume(throwing: error) }
                    }
                } else {
                    progress = provider.loadDataRepresentation(forTypeIdentifier: supported) { data, error in
                        if let data, error == nil { continuation.resume(returning: data) }
                        else { continuation.resume(throwing: ImportFailure.unavailableFile) }
                    }
                }
                lock.lock(); self.progress = progress; let stopped = cancelled; lock.unlock()
                if stopped { progress.cancel() }
            }
        } onCancel: { self.cancel() }
    }
}


struct ReceiptPhotoQueueProgressView: View {
    let progress: ReceiptWorkspace.PhotoQueueProgress
    let cancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.24).ignoresSafeArea().accessibilityHidden(true)
            VStack(spacing: 14) {
                Text(progress.total == 1 ? "Adding photo" : "Adding photos").font(.headline)
                ProgressView(value: Double(progress.prepared), total: Double(progress.total)) {
                    if progress.prepared < progress.total {
                        Text("Preparing photo \(progress.prepared + 1) of \(progress.total)")
                    } else {
                        Text("Saving to review inbox")
                    }
                }
                .font(.subheadline)
                if progress.prepared < progress.total {
                    Button("Cancel", role: .cancel, action: cancel).buttonStyle(ReceiptSecondaryStyle())
                }
            }
            .padding(20)
            .frame(maxWidth: 320)
            .modifier(ReceiptImportSurface(radius: 24))
            .padding(.horizontal, 24)
            .accessibilityIdentifier("photoQueueProgress")
            .accessibilityAddTraits(.isModal)
        }
    }
}
