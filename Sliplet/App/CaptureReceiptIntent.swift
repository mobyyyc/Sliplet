import AppIntents
import Foundation
import Observation

enum CaptureDestination: String, AppEnum {
    case camera
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Receipt capture")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.camera: "Receipt camera"]
}

struct CaptureReceiptIntent: OpenIntent {
    static let title: LocalizedStringResource = "Scan a receipt"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title: "Camera", default: .camera) var target: CaptureDestination

    @MainActor func perform() async throws -> some IntentResult {
        #if !CAPTURE_CONTROL
        CaptureRequest.shared.request()
        #endif
        return .result()
    }
}

#if !CAPTURE_CONTROL
@MainActor @Observable final class CaptureRequest {
    static let shared = CaptureRequest()
    private(set) var pending: ContinuousClock.Instant?

    func request() { pending = .now }

    func consume(now: ContinuousClock.Instant = .now) -> Bool {
        defer { pending = nil }
        guard let pending else { return false }
        return now - pending < .seconds(30)
    }
}

struct ReceiptShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CaptureReceiptIntent(), phrases: [
            "Scan a receipt with \(.applicationName)",
            "Take a receipt photo with \(.applicationName)"
        ], shortTitle: "Scan receipt", systemImageName: "viewfinder")
    }
}
#endif
