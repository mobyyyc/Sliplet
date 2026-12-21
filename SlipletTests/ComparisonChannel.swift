#if targetEnvironment(simulator)
import Foundation
import CryptoKit
import ImageIO
#if canImport(Sliplet)
@testable import Sliplet
#endif

/// Only a per-run transport key crosses into the Paddle test host, never the archive password.
struct ComparisonChannel {
    let root: URL
    private let key: SymmetricKey

    init(_ root: URL) throws {
        self.root = root
        let pipe = try FileHandle(forReadingFrom: root.appendingPathComponent("key"))
        defer { try? pipe.close() }
        guard let bytes = try pipe.readToEnd(), bytes.count == 32 else { throw CocoaError(.fileReadCorruptFile) }
        key = SymmetricKey(data: bytes)
    }

    func put(_ bytes: Data, _ name: String) throws {
        let box = try AES.GCM.seal(bytes, using: key, authenticating: Data(name.utf8))
        guard let combined = box.combined else { throw CocoaError(.fileWriteUnknown) }
        try combined.write(to: root.appendingPathComponent(name), options: .atomic)
    }

    func get(_ name: String) throws -> Data {
        let bytes = try Data(contentsOf: root.appendingPathComponent(name))
        return try AES.GCM.open(AES.GCM.SealedBox(combined: bytes), using: key, authenticating: Data(name.utf8))
    }

    func pixels(_ index: Int) throws -> CGImage {
        guard let src = CGImageSourceCreateWithData(try get("image-\(index)") as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { throw CocoaError(.fileReadCorruptFile) }
        return image
    }
}
#endif

#if targetEnvironment(simulator)
/// Private timing and evidence stay encrypted. Only aggregate metrics leave replay.
struct TimedRead: Codable {
    let lines: [ReceiptOCRLine]?
    let milliseconds: Double
}

struct ReplayBand: Codable {
    let rect: CGRect
    let anchorIDs: [UUID]
    let isTotal: Bool
}
#endif
