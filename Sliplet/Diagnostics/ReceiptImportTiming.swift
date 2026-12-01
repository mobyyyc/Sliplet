import Foundation
#if DEBUG
import OSLog
#endif

/// Opt-in local profiling. Every event contains a fixed stage and elapsed milliseconds.
enum ReceiptImportTiming {
    enum Stage: String {
        case cameraCapture, cameraPreviewDecode, cameraDismissal
        case importInput, importValidate, shareAccept, importToPhoto, photoPrepare, uploadPrepare
        case localImage, localVision, localReview
        case aiRequest, aiResponse, aiValidate, aiDecode, aiReview
        case saveCheckpoint, saveCommit, saveToDetail, saveWalletRefresh
    }

    typealias Start = ContinuousClock.Instant?

    #if DEBUG
    private static let enabled = ProcessInfo.processInfo.arguments.contains("--measure-receipt-import")
    private static let logger = Logger(subsystem: "com.mobyyyc.RcpLens", category: "ReceiptImportTiming")
    #endif

    static func begin() -> Start {
        #if DEBUG
        if enabled { return .now }
        #endif
        return nil
    }

    static func end(_ stage: Stage, since start: Start) {
        #if DEBUG
        guard let start else { return }
        let elapsed = start.duration(to: .now).components
        let milliseconds = Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15
        logger.notice("\(stage.rawValue, privacy: .public) \(milliseconds, format: .fixed(precision: 3), privacy: .public)")
        #endif
    }
}
