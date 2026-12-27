import XCTest
@testable import Sliplet

@MainActor final class ReceiptStorageTests: XCTestCase {
    func testDatabaseAccountingAndAtomicSelection() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try ReceiptStore(directory: root, keyProvider: SearchFixture.Key())
        let inbox = SharedReceiptInbox(directory: root.appendingPathComponent("Inbox"))
        let initial = try await store.storageUsage()
        XCTAssertGreaterThan(initial.allocated, 0)
        XCTAssertEqual(initial.originals + initial.pending + initial.records + initial.deleted, 0)
        let bytes = try SyntheticFixture.imageData()
        let fixture = SplitFixture.record(amounts: [100])
        let first = try await store.create(extraction: fixture.original, originalImage: bytes, mediaType: "image/png")
        let one = try await store.storageUsage()
        let second = try await store.create(extraction: fixture.original, originalImage: bytes, mediaType: "image/png")
        let both = try await store.storageUsage()
        // Two separately stored encrypted copies occupy space even if the image bytes match.
        XCTAssertEqual(both.originals, one.originals * 2)
        let checkpoint = ReceiptImportCheckpoint(id: UUID(), fromCamera: true, adjustment: .init(),
            step: 0, useAI: false, covers: [], review: nil, quickRead: .queued)
        try await store.saveQuickCapture(checkpoint, bytes: bytes)
        try inbox.add(bytes)
        try inbox.add(bytes)
        XCTAssertEqual(try inbox.pendingIDs().count, 1)
        let usage = try await ReceiptStorageUsage.measure(store: store, inbox: inbox)
        XCTAssertGreaterThan(usage.database.pending, 0)
        XCTAssertGreaterThan(usage.inbox ?? 0, 0)
        XCTAssertEqual(usage.breakdown.reduce(0,+), usage.total)
        let permit = ReceiptOperationPermit()
        let revised = try await store.organize(id: second.id, expectedRevision: second.current.id, action: .star)
        do {
            _ = try await store.moveToTrash([first, second], permit: permit)
            XCTFail("Stale selection must roll back the entire move")
        } catch { XCTAssertEqual(error as? ReceiptStoreError, .editConflict) }
        let remaining = try await store.receipts()
        XCTAssertEqual(remaining.count, 2)
        let entries = try await store.moveToTrash([first, revised], permit: permit)
        let trash = try await store.storageUsage()
        XCTAssertEqual(trash.originals + trash.records, 0)
        XCTAssertEqual(trash.pending, usage.database.pending)
        XCTAssertGreaterThan(trash.deleted, both.originals)
        for entry in entries { try await store.changeTrash(entry, action: .restore, permit: permit) }
        let restored = try await store.originalImage(receiptID: first.id)
        XCTAssertEqual(restored, bytes)
        let pending = try await store.hasPendingImport()
        XCTAssertTrue(pending)
        XCTAssertEqual(try inbox.pendingIDs().count, 1)
        try await store.close()
    }

    func testConservativeCleanupAndRecheck() throws {
        let manager = FileManager.default
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: root) }
        func stage(_ owner: UUID) throws -> URL {
            let dir = ReceiptTemporaryFiles.directory(prefix: "SlipletBackup-", root: root, owner: owner)
            try manager.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(repeating: 1, count: 8192).write(to: dir.appendingPathComponent("selected.slipletbackup"))
            return dir
        }
        let active = try stage(ReceiptTemporaryFiles.session)
        let abandoned = try stage(UUID())
        let changed = try stage(UUID())
        let unrelated = root.appendingPathComponent("personal.slipletbackup")
        try Data([2]).write(to: unrelated)
        let linked = try stage(UUID())
        try manager.createSymbolicLink(at: linked.appendingPathComponent("link"), withDestinationURL: unrelated)
        let later = Date.now.addingTimeInterval(172800)
        XCTAssertTrue(try ReceiptTemporaryFiles.scan(root: root).candidates.isEmpty)
        let scan = try ReceiptTemporaryFiles.scan(root: root, now: later)
        XCTAssertEqual(scan.candidates.count, 2)
        let revoked = ReceiptOperationPermit()
        revoked.revoke()
        XCTAssertThrowsError(try ReceiptTemporaryFiles.clear(scan.candidates, permit: revoked, root: root, now: later))
        XCTAssertTrue(manager.fileExists(atPath: abandoned.path))
        try Data(repeating: 3, count: 16384).write(to: changed.appendingPathComponent("new"))
        let skipped = try ReceiptTemporaryFiles.clear(scan.candidates, permit: ReceiptOperationPermit(), root: root, now: later)
        XCTAssertEqual(skipped, 1)
        XCTAssertFalse(manager.fileExists(atPath: abandoned.path))
        for path in [active, changed, linked, unrelated] { XCTAssertTrue(manager.fileExists(atPath: path.path)) }
        XCTAssertEqual(try Data(contentsOf: unrelated), Data([2]))
    }

    func testCategoriesDoNotExceedAllocatedBytes() {
        let usage = ReceiptStorageUsage(database: .init(allocated: 100, originals: 100, records: 44, pending: 17, deleted: 900),
                                        inbox: 25, temporary: .init(bytes: 20), available: 0, measuredAt: .now)
        XCTAssertEqual(usage.total, 145)
        XCTAssertEqual(usage.breakdown.reduce(0,+), usage.total)
        XCTAssertTrue(usage.breakdown.allSatisfy { $0 >= 0 })
        XCTAssertEqual(usage.temporary.reclaimable, 0)
    }
}
