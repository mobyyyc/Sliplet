import UIKit
import XCTest
@testable import PaddleOCRDemo

/// The input is already oriented. The inverse transform maps prepared pixels
/// to original oriented pixels, both with a top-left origin.
struct PaddleGeometry {
    let original: CGSize
    var inverse: CGAffineTransform = .identity

    func box(_ polygon: [[Int32]]) throws -> ReceiptOCRBox {
        guard polygon.count == 4, original.width > 0, original.height > 0 else {
            throw ReceiptValidationError.invalidEvidence
        }
        let corners = try polygon.map { point -> CGPoint in
            guard point.count == 2 else { throw ReceiptValidationError.invalidEvidence }
            let p = CGPoint(x: Int(point[0]), y: Int(point[1])).applying(inverse)
            guard p.x.isFinite, p.y.isFinite else { throw ReceiptValidationError.invalidEvidence }
            return CGPoint(x: min(1, max(0, p.x / original.width)), y: min(1, max(0, 1 - p.y / original.height)))
        }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        let x = xs.min()!, y = ys.min()!
        return try ReceiptOCRBox(x: x, y: y, width: xs.max()! - x, height: ys.max()! - y)
    }
}

struct PaddlePass {
    let id = UUID()
    let detector: String
    let recognizer: String
    let lines: [ReceiptOCRLine]
    let polygons: [UUID: [[Int32]]]
}

enum PaddleReceiptProbe {
    static func read(_ image: CGImage, geometry: PaddleGeometry,
                     center: NotificationCenter = .default, onReady: () -> Void = {}) async throws -> PaddlePass {
        try Task.checkCancellation()
        let task = Task.detached(priority: .userInitiated) { try await run(image, geometry: geometry) }
        let observer = center.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                          object: nil, queue: nil) { _ in task.cancel() }
        defer { center.removeObserver(observer) }
        onReady()
        return try await withTaskCancellationHandler {
            let pass = try await task.value
            try Task.checkCancellation()
            return pass
        } onCancel: { task.cancel() }
    }

    // One manager per run. No sessions or user pixels survive in a global cache.
    private static func run(_ image: CGImage, geometry: PaddleGeometry) async throws -> PaddlePass {
        try Task.checkCancellation()
        guard image.width <= 4096, image.height <= 4096 else { throw ReceiptValidationError.invalidEvidence }
        let manager = ORTSessionManager()
        try await manager.loadModels(executionProvider: .cpu)
        try Task.checkCancellation()
        let engine = try OCREngine(sessionManager: manager)
        let result = try await engine.run(image)
        try Task.checkCancellation()
        var lines = [ReceiptOCRLine]()
        var polygons = [UUID: [[Int32]]]()
        for observation in result.results {
            try Task.checkCancellation()
            guard observation.confidence.isFinite, (0...1).contains(observation.confidence) else {
                throw ReceiptValidationError.invalidEvidence
            }
            let id = UUID()
            let box = try geometry.box(observation.polygon)
            lines.append(ReceiptOCRLine(id: id, text: observation.text,
                engineConfidence: observation.confidence, boundingBox: box))
            polygons[id] = observation.polygon
        }
        try Task.checkCancellation()
        return try PaddlePass(detector: ModelConfig.detection().name, recognizer: ModelConfig.recognition().name,
                              lines: lines, polygons: polygons)
    }
}

final class SlipletPaddleTests: XCTestCase {
    private func fixture() throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 700), format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 900, height: 700))
            for (i, text) in ["MAPLE MARKET", "2026-03-17", "MILK  3.50", "苹果  2.00", "CAFÉ  4.00", "TOTAL  9.50"].enumerated() {
                (text as NSString).draw(at: CGPoint(x: 80, y: 40 + 100 * i),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 52, weight: .medium), .foregroundColor: UIColor.black])
            }
        }
        return try XCTUnwrap(image.cgImage)
    }

    func testFictionalReceipt() async throws {
        let image = try fixture()
        let pass = try await PaddleReceiptProbe.read(image, geometry: .init(original: CGSize(width: 900, height: 700)))
        let text = pass.lines.map(\.text).joined(separator: " ").uppercased()
        print("SLIPLET_PROBE", pass.detector, pass.recognizer, pass.lines.count,
              text.contains("苹果"), text.contains("CAFÉ"), text.contains("9.50"))
        XCTAssertEqual(pass.lines.count, pass.polygons.count)
        XCTAssertTrue(text.contains("苹果"))
        XCTAssertTrue(text.contains("CAFÉ"))
        XCTAssertTrue(text.contains("9.50"))
        let top = try XCTUnwrap(pass.lines.first { $0.text.uppercased().contains("MAPLE") }?.boundingBox)
        let bottom = try XCTUnwrap(pass.lines.first { $0.text.uppercased().contains("TOTAL") }?.boundingBox)
        XCTAssertGreaterThan(top.y, 0.75)
        XCTAssertLessThan(bottom.y, 0.3)
        XCTAssertLessThan(top.x, 0.15)
    }

    func testInverseRotationCropAndDeskew() throws {
        let quad: [[Int32]] = [[0,0],[40,0],[40,20],[0,20]]
        let size = CGSize(width: 200, height: 100)
        let rotated = PaddleGeometry(original: size, inverse: .init(a: 0, b: 1, c: -1, d: 0, tx: 120, ty: 10))
        let box = try rotated.box(quad)
        XCTAssertEqual(box.x, 0.5, accuracy: 0.00001)
        XCTAssertEqual(box.y, 0.5, accuracy: 0.00001)
        XCTAssertEqual(box.width, 0.1, accuracy: 0.00001)
        XCTAssertEqual(box.height, 0.4, accuracy: 0.00001)
        let skew = PaddleGeometry(original: size, inverse: .init(a: 1, b: -0.1, c: 0.2, d: 1, tx: 10, ty: 10))
        XCTAssertEqual(try skew.box(quad).width, 0.22, accuracy: 0.00001)
        XCTAssertEqual(try skew.box(quad).height, 0.24, accuracy: 0.00001)
        XCTAssertThrowsError(try skew.box([]))
        XCTAssertThrowsError(try skew.box(Array(repeating: [0,0], count: 4)))
    }

    func testBackgroundCancelsInFlight() async throws {
        let image = try fixture()
        let center = NotificationCenter()
        do {
            _ = try await PaddleReceiptProbe.read(image, geometry: .init(original: CGSize(width: 900, height: 700)),
                                                  center: center) {
                center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
            }
            XCTFail("Background run returned a result")
        } catch is CancellationError {}
    }

    func testCancellationBeforeLoading() async throws {
        let image = try fixture()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await PaddleReceiptProbe.read(image, geometry: .init(original: .zero))
        }
        do { _ = try await task.value; XCTFail("Cancelled run returned a result") }
        catch is CancellationError {}
    }
}
