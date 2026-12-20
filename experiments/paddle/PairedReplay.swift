
final class PairedReplay: XCTestCase {
    func testPreparedImages() async throws {
        guard let path = ProcessInfo.processInfo.environment["OCR_CHANNEL"],
              let size = ProcessInfo.processInfo.environment["OCR_SIZE"] else { throw XCTSkip() }
        let channel = try ComparisonChannel(URL(fileURLWithPath: path))
        let count = try JSONDecoder().decode(Int.self, from: channel.get("count"))
        guard try ModelConfig.detection().name == "PP-OCRv6_\(size)_det",
              try ModelConfig.recognition().name == "PP-OCRv6_\(size)_rec"
        else { throw CocoaError(.fileReadCorruptFile) }
        for i in 0..<count {
            // Atomic checkpoints are scoped to this run and authenticated when scored.
            if FileManager.default.fileExists(atPath: channel.root.appendingPathComponent("\(size)-\(i)").path) { continue }
            let image = try channel.pixels(i)
            let geometry = PaddleGeometry(original: CGSize(width: image.width, height: image.height))
            let lines: [ReceiptOCRLine]?
            do { lines = try await PaddleReceiptProbe.read(image, geometry: geometry).lines }
            catch is CancellationError { throw CancellationError() }
            catch { lines = nil }
            try channel.put(JSONEncoder().encode(lines), "\(size)-\(i)")
        }
    }
}
