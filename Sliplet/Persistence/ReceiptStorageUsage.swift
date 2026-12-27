import Foundation

struct ReceiptStorageUsage: Sendable {
    struct Database: Sendable {
        let allocated: Int64
        let originals: Int64
        let records: Int64
        let pending: Int64
        let deleted: Int64
    }

    let database: Database
    let inbox: Int64?
    let temporary: ReceiptTemporaryFiles.Scan
    let available: Int64?
    let measuredAt: Date
    var total: Int64 { database.allocated + (inbox ?? 0) + temporary.bytes }

    // SQLite payload lengths are logical. Cap the visual allocation at the physical file size.
    var breakdown: [Int64] {
        let payloads = [database.originals, database.records, database.pending, database.deleted]
        let logical = payloads.reduce(0, +)
        let scale = min(1, Double(database.allocated) / Double(max(1, logical)))
        var amounts = payloads.map { Int64(Double($0) * scale) }
        let overhead = database.allocated - amounts.reduce(0, +)
        amounts[2] += inbox ?? 0
        return amounts + [temporary.bytes, overhead]
    }

    @concurrent static func measure(store: ReceiptStore, inbox: SharedReceiptInbox) async throws -> Self {
        let database = try await store.storageUsage()
        try Task.checkCancellation()
        let url = store.directory
        let available = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        return Self(database: database, inbox: try? inbox.allocatedBytes(),
                    temporary: try ReceiptTemporaryFiles.scan(), available: available.map(Int64.init), measuredAt: Date())
    }
}

/// Only explicitly marked staging folders under this app's temporary directory qualify.
/// The current process never reopens a previous process's staging directory.
enum ReceiptTemporaryFiles {
    static let session = UUID()
    struct Candidate: Equatable, Sendable {
        let url: URL
        let owner: UUID
        let modified: Date
        let bytes: Int64
    }
    struct Scan: Sendable {
        var bytes: Int64 = 0
        var candidates: [Candidate] = []
        var incomplete = false
        var reclaimable: Int64 { candidates.reduce(0) { $0 + $1.bytes } }
    }

    static func directory(prefix: String, root: URL = FileManager.default.temporaryDirectory,
                          owner: UUID = session) -> URL {
        root.appendingPathComponent(prefix + owner.uuidString + "_" + UUID().uuidString, isDirectory: true)
    }

    private static func inspect(_ folder: URL) throws -> Candidate? {
        let name = folder.lastPathComponent
        guard let prefix = ["SlipletBackup-", "SlipletReimbursement-"].first(where: { name.hasPrefix($0) })
        else { return nil }
        let ids = name.dropFirst(prefix.count).split(separator: "_", omittingEmptySubsequences: false)
        guard ids.count == 2, let owner = UUID(uuidString: String(ids[0])),
              UUID(uuidString: String(ids[1])) != nil else { return nil }
        let values = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey])
        guard values.isDirectory == true, values.isSymbolicLink != true,
              var modified = values.contentModificationDate else { return nil }
        var bytes: Int64 = 0
        var failed = false
        guard let contents = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil,
            errorHandler: { _, _ in failed = true; return false }) else { throw CocoaError(.fileReadUnknown) }
        for case let file as URL in contents {
            try Task.checkCancellation()
            let item = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey,
                                                         .fileAllocatedSizeKey, .contentModificationDateKey])
            guard item.isSymbolicLink != true, let date = item.contentModificationDate else { return nil }
            modified = max(modified, date)
            if item.isDirectory == true { continue }
            guard item.isRegularFile == true, let size = item.fileAllocatedSize else { return nil }
            bytes += Int64(size)
        }
        guard !failed else { throw CocoaError(.fileReadUnknown) }
        return Candidate(url: folder, owner: owner, modified: modified, bytes: bytes)
    }

    static func scan(root: URL = FileManager.default.temporaryDirectory, now: Date = .now) throws -> Scan {
        var result = Scan()
        for url in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            try Task.checkCancellation()
            do {
                guard let item = try inspect(url) else { continue }
                result.bytes += item.bytes
                if item.owner != session && now.timeIntervalSince(item.modified) >= 86400 {
                    result.candidates.append(item)
                }
            } catch is CancellationError { throw CancellationError() }
            catch { result.incomplete = true }
        }
        return result
    }

    static func clear(_ candidates: [Candidate], permit: ReceiptOperationPermit,
                      root: URL = FileManager.default.temporaryDirectory, now: Date = .now) throws -> Int {
        var skipped = 0
        for candidate in candidates {
            try permit.check()
            try Task.checkCancellation()
            do {
                let url = root.appendingPathComponent(candidate.url.lastPathComponent, isDirectory: true)
                guard url.standardizedFileURL.path == candidate.url.standardizedFileURL.path,
                      candidate.owner != session, now.timeIntervalSince(candidate.modified) >= 86400,
                      try inspect(url) == candidate else { skipped += 1; continue }
                try permit.check()
                try FileManager.default.removeItem(at: url)
            } catch is CancellationError { throw CancellationError() }
            catch { skipped += 1 }
        }
        return skipped
    }
}
