import Foundation
import CoreGraphics

/// Owns the protected temporary export until the system Files picker completes.
final class ReceiptReimbursementArchive: Sendable {
    private static let directoryPrefix = "SlipletReimbursement-"
    private let directory: URL
    let url: URL

    private init(directory: URL, url: URL) {
        self.directory = directory
        self.url = url
    }

    deinit { discard() }

    func discard() {
        try? FileManager.default.removeItem(at: directory)
    }

    static func prepare(_ report: ReceiptReimbursement, permit: ReceiptOperationPermit, pdf: Bool = false,
                        original: @Sendable (ReceiptReimbursement.Row) async throws -> Data) async throws -> ReceiptReimbursementArchive {
        try permit.check()
        guard !report.rows.isEmpty else { throw ReceiptStoreError.notFound }
        let manager = FileManager.default
        removeExpiredExports(in: manager.temporaryDirectory) // Older single-UUID folders only.
        if let expired = try? ReceiptTemporaryFiles.scan().candidates.filter({ $0.url.lastPathComponent.hasPrefix(directoryPrefix) }) {
            _ = try? ReceiptTemporaryFiles.clear(expired, permit: permit)
        }
        let directory = ReceiptTemporaryFiles.directory(prefix: directoryPrefix)
        let contents = directory.appendingPathComponent("Sliplet Reimbursement", isDirectory: true)
        let originals = contents.appendingPathComponent("Receipts", isDirectory: true)
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.calendar = Calendar(identifier: .gregorian)
        date.dateFormat = "yyyy-MM-dd-HHmmss"
        let output = directory.appendingPathComponent("Sliplet-Reimbursement-\(date.string(from: Date()))")
            .appendingPathExtension(pdf ? "pdf" : "zip")
        let file = ReceiptReimbursementArchive(directory: directory, url: output)
        try ReceiptBackupArchive.protectedDirectory(directory)
        if pdf {
            guard manager.createFile(atPath: output.path, contents: nil,
                                     attributes: [.protectionKey: FileProtectionType.complete, .posixPermissions: 0o600]),
                  let consumer = CGDataConsumer(url: output as CFURL) else { throw CocoaError(.fileWriteUnknown) }
            let document = try ProofPDF(consumer)
            for row in report.rows {
                try permit.check()
                try Task.checkCancellation()
                let bytes = try await original(row)
                try permit.check()
                try autoreleasepool {
                    let image = try ReceiptImage.decodeOriginal(bytes)
                    guard let raster = ReceiptDisplayImage.raster(image.bytes) else { throw ImportFailure.unsupportedImage }
                    try document.append(raster)
                }
            }
            document.close()
            try permit.check()
            guard let check = CGPDFDocument(output as CFURL), check.numberOfPages == document.pages,
                  document.pages >= report.rows.count else { throw CocoaError(.fileWriteUnknown) }
            return file
        }
        try ReceiptBackupArchive.protectedDirectory(originals)
        for (index, row) in report.rows.enumerated() {
            try permit.check()
            let bytes = try await original(row)
            try permit.check()
            try bytes.write(to: contents.appendingPathComponent(row.originalPath(number: index + 1)),
                            options: [.atomic, .completeFileProtection])
        }
        try report.csv().write(to: contents.appendingPathComponent("Expenses.csv"),
                               options: [.atomic, .completeFileProtection])
        try zip(contents, to: output, permit: permit)
        try manager.removeItem(at: contents)
        try permit.check()
        return file
    }

    private static func zip(_ directory: URL, to output: URL, permit: ReceiptOperationPermit) throws {
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        // This reading option creates a local ZIP snapshot of a directory.
        NSFileCoordinator().coordinate(readingItemAt: directory, options: .forUploading, error: &coordinationError) { snapshot in
            result = Result {
                try permit.check()
                guard FileManager.default.createFile(atPath: output.path, contents: nil,
                    attributes: [.protectionKey: FileProtectionType.complete, .posixPermissions: 0o600]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let input = try FileHandle(forReadingFrom: snapshot)
                defer { try? input.close() }
                let target = try FileHandle(forWritingTo: output)
                defer { try? target.close() }
                while let bytes = try input.read(upToCount: 1_048_576), !bytes.isEmpty {
                    try permit.check()
                    try target.write(contentsOf: bytes)
                }
                try target.synchronize()
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        try result.get()
    }

    private static func removeExpiredExports(in temporary: URL) {
        let manager = FileManager.default
        let cutoff = Date.now.addingTimeInterval(-86_400)
        guard let entries = try? manager.contentsOfDirectory(at: temporary, includingPropertiesForKeys: [.creationDateKey]) else { return }
        for entry in entries where entry.lastPathComponent.hasPrefix(directoryPrefix) {
            let suffix = entry.lastPathComponent.dropFirst(directoryPrefix.count)
            guard UUID(uuidString: String(suffix)) != nil,
                  let created = try? entry.resourceValues(forKeys: [.creationDateKey]).creationDate, created < cutoff else { continue }
            try? manager.removeItem(at: entry)
        }
    }
}
