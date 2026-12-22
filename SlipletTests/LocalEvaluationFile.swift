#if DEBUG && targetEnvironment(simulator)
import CryptoKit
import Foundation
@testable import Sliplet

/// Simulator-only plaintext transport for an explicitly exported evaluation set.
/// The production wallet and backup readers never accept this format.
final class LocalEvaluationFile {
    private static let magic = Data("Sliplet-local-eval-v1\n".utf8)
    private let encrypted: ReceiptBackupArchive.Reader?
    private let plain: FileHandle?

    init(url: URL, password: String) throws {
        if url.pathExtension == "slipletplain" {
            encrypted = nil
            let handle = try FileHandle(forReadingFrom: url)
            plain = handle
            guard try handle.read(upToCount: Self.magic.count) == Self.magic else {
                throw ReceiptBackupError.invalidArchive
            }
        } else {
            encrypted = try ReceiptBackupArchive.Reader(url: url, password: password)
            plain = nil
        }
    }

    func read(maximum: Int, permit: ReceiptOperationPermit) throws -> Data {
        if let encrypted { return try encrypted.read(maximum: maximum, permit: permit) }
        try permit.check()
        guard let plain, let prefix = try plain.read(upToCount: 4), prefix.count == 4 else {
            throw ReceiptBackupError.invalidArchive
        }
        let size = prefix.reduce(0) { ($0 << 8) | Int($1) }
        guard size > 0, size <= maximum, let bytes = try plain.read(upToCount: size),
              bytes.count == size else { throw ReceiptBackupError.invalidArchive }
        return bytes
    }

    func finish() throws {
        if let encrypted { return try encrypted.finish() }
        guard let plain, try plain.read(upToCount: 1)?.isEmpty != false else {
            throw ReceiptBackupError.invalidArchive
        }
        try plain.close()
    }

    /// Write only to a private staging directory. Publish after the last frame
    /// and original image digests have all been verified.
    static func unpack(_ archive: URL, password: String, destination: URL) throws -> Int {
        let reader = try ReceiptBackupArchive.Reader(url: archive, password: password)
        let permit = ReceiptOperationPermit()
        let decoder = JSONDecoder()
        let header = try reader.read(maximum: 1024, permit: permit)
        let manifest = try decoder.decode(ReceiptStore.EvaluationManifest.self, from: header)
        guard manifest.format == "sliplet-evaluation-v1", manifest.count >= 0 else {
            throw ReceiptBackupError.unsupported
        }
        try magic.write(to: destination, options: .withoutOverwriting)
        let file = try FileHandle(forWritingTo: destination)
        defer { try? file.close() }
        try file.seekToEnd()
        func write(_ bytes: Data) throws {
            var n = UInt32(bytes.count).bigEndian
            try file.write(contentsOf: withUnsafeBytes(of: &n) { Data($0) })
            try file.write(contentsOf: bytes)
        }
        try write(header)
        for _ in 0..<manifest.count {
            try autoreleasepool {
                let record = try reader.read(maximum: ReceiptStore.maximumRecordBytes, permit: permit)
                let label = try decoder.decode(ReceiptStore.EvaluationLabel.self, from: record)
                let image = try reader.read(maximum: ReceiptStore.maximumAssetBytes, permit: permit)
                guard Data(SHA256.hash(data: image)) == label.sha256 else { throw ReceiptBackupError.invalidArchive }
                try write(record)
                try write(image)
            }
        }
        try reader.finish()
        try file.synchronize()
        return manifest.count
    }
}
#endif
