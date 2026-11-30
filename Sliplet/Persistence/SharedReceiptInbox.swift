import Darwin
import Foundation

/// The app group holds only the image awaiting import. Wallet data stays in app-private storage.
struct SharedReceiptInbox: Sendable {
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
            case .full: "A shared receipt is already waiting. Review or discard it in Sliplet before adding another."
            case .changed: "This shared receipt is no longer available."
            }
        }
    }

    func pendingID() throws -> UUID? {
        try withLock { try pendingFile(in: $0)?.id }
    }

    func add(_ bytes: Data) throws {
        try ReceiptImage.validateForHandoff(bytes)
        try withLock { directory in
            guard try pendingFile(in: directory) == nil else { throw Failure.full }
            let temporary = directory.appendingPathComponent(".incoming")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try bytes.write(to: temporary, options: .completeFileProtection)
            let file = try FileHandle(forWritingTo: temporary)
            defer { try? file.close() }
            try file.synchronize()
            let destination = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("image")
            try FileManager.default.moveItem(at: temporary, to: destination)
        }
    }

    func read(_ id: UUID) throws -> Data {
        try withLock { directory in
            guard let pending = try pendingFile(in: directory), pending.id == id else { throw Failure.changed }
            return try Self.readImage(at: pending.url)
        }
    }

    func remove(_ id: UUID) throws {
        try withLock { directory in
            guard let pending = try pendingFile(in: directory), pending.id == id else { return }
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

    private func pendingFile(in directory: URL) throws -> (id: UUID, url: URL)? {
        for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        where url.pathExtension == "image" {
            if let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) { return (id, url) }
        }
        return nil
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
