import Darwin
import Foundation
import ImageIO

/// The app group holds images awaiting import. Wallet data stays in app-private storage.
struct SharedReceiptInbox: Sendable {
    static let maximumCount = 8
    private static let maximumBytes = 96 * 1024 * 1024
    private static let groupID = "group.com.mobyyyc.RcpLens"
    private let directory: URL?

    init(directory: URL? = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: Self.groupID
    )?.appendingPathComponent("ReceiptHandoff", isDirectory: true)) {
        self.directory = directory
    }

    enum Failure: LocalizedError {
        case unavailable, full, changed

        var errorDescription: String? {
            switch self {
            case .unavailable: "Sliplet couldn’t access shared storage. Try again."
            case .full: "The review inbox is full. Open Sliplet to review or discard a waiting photo, then try again."
            case .changed: "This shared receipt is no longer available."
            }
        }
    }

    func pendingIDs() throws -> [UUID] {
        try withLock { try pendingFiles(in: $0).map(\.id) }
    }

    func add(_ bytes: Data) throws {
        try ReceiptImage.validateForHandoff(bytes)
        try withLock { directory in
            let files = try pendingFiles(in: directory)
            guard files.count < Self.maximumCount else { throw Failure.full }
            let usedBytes = try files.reduce(0) { total, file in
                guard let count = try file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
                    throw Failure.unavailable
                }
                return total + count
            }
            guard bytes.count <= Self.maximumBytes - usedBytes else { throw Failure.full }

            let (order, overflow) = (files.last?.order ?? 0).addingReportingOverflow(1)
            guard !overflow else { throw Failure.unavailable }
            let temporary = directory.appendingPathComponent(".incoming")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try bytes.write(to: temporary, options: .completeFileProtection)
            let file = try FileHandle(forWritingTo: temporary)
            defer { try? file.close() }
            try file.synchronize()
            let destination = directory.appendingPathComponent("\(order)-\(UUID().uuidString).image")
            try FileManager.default.moveItem(at: temporary, to: destination)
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
            guard let pending = try pendingFiles(in: directory).first(where: { $0.id == id }) else { return }
            try FileManager.default.removeItem(at: pending.url)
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

        init?(_ url: URL) {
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
        }
    }

    private func pendingFiles(in directory: URL) throws -> [PendingFile] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .compactMap(PendingFile.init)
            .sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) }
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
        // A killed writer can leave its unpublished file. It cannot be a pending receipt.
        let abandoned = directory.appendingPathComponent(".incoming")
        if FileManager.default.fileExists(atPath: abandoned.path) {
            try FileManager.default.removeItem(at: abandoned)
        }
        return try work(directory)
    }
}
