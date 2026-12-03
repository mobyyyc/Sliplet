import Darwin
import Foundation
import ImageIO

/// The app group holds images awaiting import. Wallet data stays in app-private storage.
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
            case .full: "There isn’t room for this selection. Share fewer photos or free space in Sliplet’s review inbox."
            case .selectionTooLarge: "This selection is too large. Share fewer photos at a time."
            case .changed: "This shared receipt is no longer available."
            }
        }
    }

    func pendingIDs() throws -> [UUID] {
        try withLock { try pendingFiles(in: $0).map(\.id) }
    }

    func add(_ bytes: Data) throws {
        try publish(count: 1) { _ in bytes }
    }

    func addBatch(from urls: [URL]) throws {
        try publish(count: urls.count) { try Self.readImage(at: urls[$0]) }
    }

    private func publish(count: Int, load: (Int) throws -> Data) throws {
        guard count > 0 else { throw ImportFailure.unavailableFile }
        try withLock { directory in
            let files = try pendingFiles(in: directory)
            guard count <= Self.maximumCount - files.count else { throw Failure.full }
            let usedBytes = try files.reduce(0) { total, file in
                guard let count = try file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
                    throw Failure.unavailable
                }
                return total + count
            }
            let lastOrder = files.last?.order ?? 0
            let (_, overflow) = lastOrder.addingReportingOverflow(count)
            guard !overflow else { throw Failure.unavailable }

            let temporary = directory.appendingPathComponent(".incoming", isDirectory: true)
            let manager = FileManager.default
            try manager.createDirectory(at: temporary, withIntermediateDirectories: false)
            defer { try? manager.removeItem(at: temporary) }

            let staged = (0..<count).map { index in
                temporary.appendingPathComponent("\(lastOrder + index + 1)-\(UUID().uuidString).image")
            }
            var remainingBytes = Self.maximumBytes - usedBytes
            for (index, target) in staged.enumerated() {
                let bytes = try load(index)
                guard bytes.count <= remainingBytes else { throw Failure.full }
                try ReceiptImage.validateForHandoff(bytes)
                try bytes.write(to: target, options: .completeFileProtection)
                let file = try FileHandle(forWritingTo: target)
                defer { try? file.close() }
                try file.synchronize()
                remainingBytes -= bytes.count
            }

            if count == 1, let file = staged.first {
                try manager.moveItem(at: file, to: directory.appendingPathComponent(file.lastPathComponent))
            } else {
                // Renaming the directory publishes the entire batch in one filesystem operation.
                let destination = directory.appendingPathComponent("\(UUID().uuidString).batch", isDirectory: true)
                try manager.moveItem(at: temporary, to: destination)
            }
        }
    }

    func read(_ id: UUID) throws -> Data {
        try withLock { directory in
            guard let pending = try pendingFiles(in: directory).first(where: { $0.id == id }) else {
                throw Failure.changed
            }
            return try Self.readImage(at: pending.url)
        }
    }

    func thumbnail(_ id: UUID) throws -> CGImage? {
        let url = try withLock { directory in
            try pendingFiles(in: directory).first(where: { $0.id == id })?.url
        }
        guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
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
    static func readImage(at url: URL) throws -> Data {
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
            guard url.pathExtension == "image" else { return nil }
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

    private func withLock<T>(_ work: (URL) throws -> T) throws -> T {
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
        if FileManager.default.fileExists(atPath: abandoned.path) {
            try FileManager.default.removeItem(at: abandoned)
        }
        return try work(directory)
    }
}
