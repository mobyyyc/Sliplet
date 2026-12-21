
final class PairedReplay: XCTestCase {
    private func timed(_ image: CGImage, _ geometry: PaddleGeometry) async throws -> TimedRead {
        let start = ProcessInfo.processInfo.systemUptime
        let lines: [ReceiptOCRLine]?
        do { lines = try await PaddleReceiptProbe.read(image, geometry: geometry).lines }
        catch is CancellationError { throw CancellationError() }
        catch { lines = nil }
        return TimedRead(lines: lines, milliseconds: (ProcessInfo.processInfo.systemUptime - start) * 1000)
    }

    func testPreparedImages() async throws {
        guard let path = ProcessInfo.processInfo.environment["OCR_CHANNEL"],
              let size = ProcessInfo.processInfo.environment["OCR_SIZE"] else { throw XCTSkip() }
        let channel = try ComparisonChannel(URL(fileURLWithPath: path))
        let count = try JSONDecoder().decode(Int.self, from: channel.get("count"))
        guard try ModelConfig.detection().name == "PP-OCRv6_\(size)_det",
              try ModelConfig.recognition().name == "PP-OCRv6_\(size)_rec"
        else { throw CocoaError(.fileReadCorruptFile) }
        for i in 0..<count {
            let key = "\(size)-\(i)"
            if FileManager.default.fileExists(atPath: channel.root.appendingPathComponent(key).path) { continue }
            let image = try channel.pixels(i)
            let geometry = PaddleGeometry(original: CGSize(width: image.width, height: image.height))
            let band = try JSONDecoder().decode(ReplayBand?.self, from: channel.get("band-\(i)"))
            // Alternate order to avoid always measuring a region after the full image.
            func region() async throws {
                guard let band else { return }
                guard let crop = image.cropping(to: band.rect) else { throw CocoaError(.fileReadCorruptFile) }
                let transform = CGAffineTransform(translationX: band.rect.minX, y: band.rect.minY)
                let read = try await timed(crop, PaddleGeometry(original: geometry.original, inverse: transform))
                try channel.put(JSONEncoder().encode(read), "region-" + key)
            }
            if i.isMultiple(of: 2) { try await region() }
            let read = try await timed(image, geometry)
            if !i.isMultiple(of: 2) { try await region() }
            try channel.put(JSONEncoder().encode(read), key)
        }
    }
}
