import CryptoKit
import Darwin
import Foundation
import ImageIO

/// The app group holds receipt files awaiting import. Wallet data stays in app-private storage.
struct SharedReceiptInbox: Sendable {
    static let maximumCount = 8
    static let maximumBytes = 96 * 1024 * 1024
    private static let groupID = "group.com.mobyyyc.RcpLens"
    private let directory: URL?

    init(directory: URL? = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: Self.groupID
    )?.appendingPathComponent("ReceiptHandoff", isDirectory: true)) {
        self.directory = directory
    }

    enum Failure: LocalizedError {
        case unavailable, full, selectionTooLarge, changed

        var errorDescription: String? {
            switch self {
            case .unavailable: "Sliplet couldn’t access shared storage. Try again."
            case .full: "There isn’t room for this selection. Choose fewer receipts or free space in the review inbox."
            case .selectionTooLarge: "This selection is too large. Choose fewer receipts at a time."
            case .changed: "This shared receipt is no longer available."
            }
        }
    }

    func allocatedBytes() throws -> Int64 {
        try withLock(cleanAbandoned: false) { directory in
            try pendingFiles(in: directory).reduce(Int64(0)) { total, file in
                let values = try file.url.resourceValues(forKeys: [.fileAllocatedSizeKey, .isSymbolicLinkKey])
                guard values.isSymbolicLink != true, let bytes = values.fileAllocatedSize else { throw Failure.unavailable }
                return total + Int64(bytes)
            }
        }
    }

    func pendingIDs() throws -> [UUID] {
        try withLock { try pendingFiles(in: $0).map(\.id) }
    }

    struct Addition: Sendable {
        let ids: [UUID]
        let duplicatesSkipped: Int
    }

    @discardableResult
    func add(_ bytes: Data) throws -> Addition {
        try publish(count: 1) { _ in bytes }
    }

    @discardableResult
    func addBatch(from urls: [URL], commit: (() throws -> Void) throws -> Void = { try $0() }) throws -> Addition {
        try publish(count: urls.count, commit: commit) { try Self.readFile(at: urls[$0]) }
    }

    @MainActor
    func addSelection(count: Int,
                           excluding knownPhotos: Set<Data> = [],
                           didStage: (Int) -> Void = { _ in },
                           commit: @escaping @Sendable (() throws -> Void) throws -> Void = { try $0() },
                           load: (Int) async throws -> Data) async throws -> Addition {
        guard count > 0 else { throw ImportFailure.unavailableFile }
        guard count <= Self.maximumCount else { throw Failure.full }

        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: directory) }

        var urls: [URL] = []
        var seen = knownPhotos
        var remainingBytes = Self.maximumBytes
        for index in 0..<count {
            try Task.checkCancellation()
            let bytes = try await load(index)
            guard !bytes.isEmpty, bytes.count <= ReceiptImage.maximumBytes else { throw ImportFailure.tooLarge }
            let hash = await Task.detached(priority: .userInitiated) { Data(SHA256.hash(data: bytes)) }.value
            try Task.checkCancellation()
            if seen.insert(hash).inserted {
                guard bytes.count <= remainingBytes else { throw Failure.selectionTooLarge }
                let url = directory.appendingPathComponent(String(index))
                try await Task.detached(priority: .userInitiated) {
                    try bytes.write(to: url, options: .completeFileProtection)
                }.value
                try Task.checkCancellation()
                remainingBytes -= bytes.count
                urls.append(url)
            }
            didStage(index + 1)
        }

        try Task.checkCancellation()
        guard !urls.isEmpty else { return Addition(ids: [], duplicatesSkipped: count) }
        let photos = urls
        let publish = Task.detached(priority: .userInitiated) { try addBatch(from: photos, commit: commit) }
        let result = try await withTaskCancellationHandler {
            try await publish.value
        } onCancel: { publish.cancel() }
        return Addition(ids: result.ids, duplicatesSkipped: count - result.ids.count)
    }

    private func publish(count: Int, commit: (() throws -> Void) throws -> Void = { try $0() },
                         load: (Int) throws -> Data) throws -> Addition {
        guard count > 0 else { throw ImportFailure.unavailableFile }
        return try withLock { directory in
            try Task.checkCancellation()
            let files = try pendingFiles(in: directory)
            var remainingBytes = Self.maximumBytes
            var seen: Set<Data> = []
            for file in files {
                try Task.checkCancellation()
                guard let count = try file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
                    throw Failure.unavailable
                }
                remainingBytes -= count
                seen.insert(try Self.fingerprint(of: file.url))
            }

            let temporary = directory.appendingPathComponent(".incoming", isDirectory: true)
            let manager = FileManager.default
            try manager.createDirectory(at: temporary, withIntermediateDirectories: false)
            defer { try? manager.removeItem(at: temporary) }

            var ids: [UUID] = []
            var order = files.last?.order ?? 0
            var firstFile: URL?
            for index in 0..<count {
                try Task.checkCancellation()
                let bytes = try load(index)
                let isPDF = ReceiptPDFSource.hasHeader(bytes)
                if isPDF { _ = try ReceiptPDFSource.page(in: bytes) }
                else { try ReceiptImage.validateForHandoff(bytes) }
                guard seen.insert(Data(SHA256.hash(data: bytes))).inserted else { continue }
                guard ids.count < Self.maximumCount - files.count, bytes.count <= remainingBytes else {
                    throw Failure.full
                }
                guard order < Int.max else { throw Failure.unavailable }
                order += 1

                let id = UUID()
                let fileExtension = isPDF ? "pdf" : "image"
                let target = temporary.appendingPathComponent("\(order)-\(id.uuidString).\(fileExtension)")
                try bytes.write(to: target, options: .completeFileProtection)
                let file = try FileHandle(forWritingTo: target)
                defer { try? file.close() }
                try file.synchronize()
                ids.append(id)
                remainingBytes -= bytes.count
                if firstFile == nil { firstFile = target }
            }

            try Task.checkCancellation()
            if let firstFile {
                try commit {
                    if ids.count == 1 {
                        try manager.moveItem(at: firstFile, to: directory.appendingPathComponent(firstFile.lastPathComponent))
                    } else {
                        // A directory rename publishes all new receipt files in one filesystem operation.
                        let destination = directory.appendingPathComponent("\(UUID().uuidString).batch", isDirectory: true)
                        try manager.moveItem(at: temporary, to: destination)
                    }
                }
            }
            return Addition(ids: ids, duplicatesSkipped: count - ids.count)
        }
    }

    private static func fingerprint(of url: URL) throws -> Data {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        var total = 0
        while let data = try file.read(upToCount: 1024 * 1024), !data.isEmpty {
            try Task.checkCancellation()
            total += data.count
            guard total <= ReceiptImage.maximumBytes else { throw ImportFailure.tooLarge }
            hash.update(data: data)
        }
        return Data(hash.finalize())
    }

    func read(_ id: UUID) throws -> Data {
        try withLock { directory in
            guard let pending = try pendingFiles(in: directory).first(where: { $0.id == id }) else {
                throw Failure.changed
            }
            return try Self.readFile(at: pending.url)
        }
    }

    func thumbnail(_ id: UUID) throws -> CGImage? {
        let url = try withLock { directory in
            try pendingFiles(in: directory).first(where: { $0.id == id })?.url
        }
        guard let url else { return nil }
        if url.pathExtension == "pdf" {
            let page = try ReceiptPDFSource.page(in: Self.readFile(at: url))
            return try ReceiptPDFSource.raster(page, maximumSide: 160)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 160
        ] as CFDictionary)
    }

    func remove(_ id: UUID) throws {
        try withLock { directory in
            let files = try pendingFiles(in: directory)
            guard let pending = files.first(where: { $0.id == id }) else { return }
            if let batch = pending.batch, !files.contains(where: { $0.batch == batch && $0.id != id }) {
                try FileManager.default.removeItem(at: batch)
            } else {
                try FileManager.default.removeItem(at: pending.url)
            }
        }
    }

    /// The item provider can delete its file as soon as its callback returns.
    static func readFile(at url: URL) throws -> Data {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: ReceiptImage.maximumBytes + 1), !data.isEmpty else {
            throw ImportFailure.unavailableFile
        }
        guard data.count <= ReceiptImage.maximumBytes else { throw ImportFailure.tooLarge }
        return data
    }

    private struct PendingFile {
        let id: UUID
        let order: Int
        let url: URL
        let batch: URL?

        init?(_ url: URL, batch: URL? = nil) {
            guard ["image", "pdf"].contains(url.pathExtension) else { return nil }
            let name = url.deletingPathExtension().lastPathComponent
            if let id = UUID(uuidString: name) {
                // The single-slot inbox used an unprefixed UUID for its only waiting image.
                self.id = id
                order = 0
            } else {
                let parts = name.split(separator: "-", maxSplits: 1)
                guard parts.count == 2, let order = Int(parts[0]), order > 0,
                      let id = UUID(uuidString: String(parts[1])) else { return nil }
                self.id = id
                self.order = order
            }
            self.url = url
            self.batch = batch
        }
    }

    private func pendingFiles(in directory: URL) throws -> [PendingFile] {
        let manager = FileManager.default
        let entries = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var files = entries.compactMap { PendingFile($0) }
        for batch in entries where batch.pathExtension == "batch"
            && UUID(uuidString: batch.deletingPathExtension().lastPathComponent) != nil {
            let images = try manager.contentsOfDirectory(at: batch, includingPropertiesForKeys: nil)
            files.append(contentsOf: images.compactMap { PendingFile($0, batch: batch) })
        }
        return files.sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) }
    }

    private func withLock<T>(cleanAbandoned: Bool = true, _ work: (URL) throws -> T) throws -> T {
        guard var directory else { throw Failure.unavailable }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
        }

        let lock = open(directory.appendingPathComponent(".lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard lock >= 0 else { throw Failure.unavailable }
        defer { close(lock) }
        while flock(lock, LOCK_EX) != 0 {
            guard errno == EINTR else { throw Failure.unavailable }
        }
        defer { flock(lock, LOCK_UN) }
        // A killed writer can leave unpublished data. It cannot be a pending receipt.
        let abandoned = directory.appendingPathComponent(".incoming")
        if cleanAbandoned && FileManager.default.fileExists(atPath: abandoned.path) {
            try FileManager.default.removeItem(at: abandoned)
        }
        return try work(directory)
    }
}
