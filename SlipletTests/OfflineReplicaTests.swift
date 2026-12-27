import CryptoKit
import XCTest
@testable import Sliplet

/// Simulated server survives client restarts. Only complete, authenticated events are visible.
@MainActor private final class OfflineZone {
    enum Stop: Error { case quota, storage, staged, published }
    struct Event {
        let owner, revision, asset: UUID
        let body: Data
    }
    let scope = "Sliplet/sync/v1/\(UUID())/\(UUID())/\(UUID())"
    let cipher: ReceiptStoreCipher
    let directory: URL
    var events: [Event] = []
    var assets: [UUID: Data] = [:]
    var uploads = 0

    init(directory: URL) throws {
        self.directory = directory
        cipher = try ReceiptStoreCipher(key: SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
    }

    func read(_ event: Event) throws -> (ReceiptRecord, Data) {
        let context = "\(scope)/receipt/\(event.owner)/\(event.revision)"
        let record = try JSONDecoder().decode(ReceiptRecord.self, from: cipher.open(event.body, context: context))
        guard record.id == event.owner, record.revisions.last?.id == event.revision,
              record.asset.id == event.asset, let encrypted = assets[event.asset] else { throw ReceiptStoreError.invalidAsset }
        let bytes = try cipher.open(encrypted, context: "\(scope)/asset/\(event.owner)/\(event.asset)")
        guard record.asset.byteCount == bytes.count, record.asset.sha256 == Data(SHA256.hash(data: bytes))
        else { throw ReceiptStoreError.invalidAsset }
        return (record, bytes)
    }

    func send(_ store: ReceiptStore, stop: Stop? = nil) async throws {
        while let record = try await store.nextReplicaChange(scope: scope) {
            let id = record.id, revision = record.current.id, asset = record.asset.id
            if stop == .quota { throw Stop.quota }
            if assets[asset] == nil {
                let bytes = try await store.originalImage(receiptID: id, expectedRevision: revision)
                let file = directory.appendingPathComponent(asset.uuidString)
                defer { try? FileManager.default.removeItem(at: file) }
                let sealed = try cipher.seal(bytes, context: "\(scope)/asset/\(id)/\(asset)")
                if stop == .storage { throw Stop.storage }
                try sealed.write(to: file, options: .atomic)
                assets[asset] = try Data(contentsOf: file)
                uploads += 1
                if stop == .staged { throw Stop.staged }
            }
            if let existing = events.first(where: { $0.owner == id && $0.revision == revision }) {
                guard try read(existing).0 == record else { throw ReceiptStoreError.editConflict }
            } else {
                let body = try cipher.seal(JSONEncoder().encode(record), context: "\(scope)/receipt/\(id)/\(revision)")
                let event = Event(owner: id, revision: revision, asset: asset, body: body)
                _ = try read(event)
                events.append(event)
            }
            if stop == .published { throw Stop.published }
            try await store.acknowledgeReplicaChange(scope: scope, id: id, revision: revision)
        }
    }

    func fetch(_ store: ReceiptStore, limit: Int = .max) async throws {
        let cursor = try await store.startOfflineReplica(scope: scope)
        for (index, event) in events.enumerated().dropFirst(Int(cursor)).prefix(limit) {
            let (record, bytes) = try read(event)
            try await store.receiveReplicaChange(scope: scope, position: Int64(index + 1), record: record, bytes: bytes)
        }
    }
}

@MainActor final class OfflineReplicaTests: XCTestCase {
    private var roots: [URL] = []
    override func tearDown() async throws {
        await MainActor.run { for root in roots { try? FileManager.default.removeItem(at: root) }; roots = [] }
    }

    private func folder() throws -> URL {
        let url = try ReceiptBackupArchive.temporaryDirectory()
        roots.append(url)
        return url
    }

    private func open(_ url: URL, _ key: UInt8, fail: ReceiptStore.FaultPoint? = nil) throws -> ReceiptStore {
        try ReceiptStore(directory: url, keyProvider: ReceiptBackupTemporaryKey(bytes: Data(repeating: key, count: 32)),
                         fault: { if $0 == fail { throw ReceiptStoreError.injectedFailure } })
    }

    private func create(_ store: ReceiptStore) async throws -> ReceiptRecord {
        let fixture = SplitFixture.record(amounts: [101, 200], adjustments: [(.tax, 3)])
        return try await store.create(extraction: fixture.original, originalImage: SyntheticFixture.imageData(), mediaType: "image/png")
    }

    func testOfflineEditsRestartAndInitialMerge() async throws {
        let zone = try OfflineZone(directory: folder())
        let root = try folder(), other = try folder()
        let a = try open(root, 1), b = try open(other, 2)
        let first = try await create(a)
        _ = try await a.startOfflineReplica(scope: zone.scope)
        _ = try await b.startOfflineReplica(scope: zone.scope)
        let second = try await create(b)
        try await zone.send(a)
        try await zone.fetch(b)
        var changed = first.current.fields
        changed.merchant = "Fictional edit"
        let edit = try await a.revise(id: first.id, expectedRevision: first.current.id, fields: changed)
        let another = try await b.revise(id: second.id, expectedRevision: second.current.id, fields: second.current.fields)
        try await a.acknowledgeReplicaChange(scope: zone.scope, id: first.id, revision: first.current.id)
        try await a.close()
        let reopened = try open(root, 1)
        try await zone.send(b)
        try await zone.send(reopened)
        try await zone.fetch(reopened, limit: 1)
        try await reopened.close()
        let restarted = try open(root, 1)
        let position = try await restarted.startOfflineReplica(scope: zone.scope)
        XCTAssertEqual(position, 1)
        try await zone.fetch(restarted)
        try await zone.fetch(b)
        for store in [restarted, b] {
            let records = try await store.receipts()
            XCTAssertEqual(records.count, 2)
            XCTAssertTrue(records.contains(edit) && records.contains(another))
            let pending = try await store.nextReplicaChange(scope: zone.scope)
            XCTAssertNil(pending)
        }
        XCTAssertEqual(zone.uploads, 2)
        XCTAssertEqual(zone.events.count, 3)
        do { _ = try await b.startOfflineReplica(scope: "different"); XCTFail() }
        catch ReceiptStoreError.authenticationFailed {}
    }

    func testQuotaStorageStagingAndLostAcknowledgment() async throws {
        let zone = try OfflineZone(directory: folder())
        let root = try folder()
        let a = try open(root, 1)
        _ = try await a.startOfflineReplica(scope: zone.scope)
        var original = try SyntheticFixture.imageData()
        original.append(Data(repeating: 0, count: 16 * 1024 * 1024))
        let fixture = SplitFixture.record(amounts: [101, 200], adjustments: [(.tax, 3)])
        let first = try await a.create(extraction: fixture.original, originalImage: original, mediaType: "image/png")
        for stop in [OfflineZone.Stop.quota, .storage, .staged, .published] {
            do { try await zone.send(a, stop: stop); XCTFail() }
            catch let error as OfflineZone.Stop { XCTAssertEqual(error, stop) }
            XCTAssertEqual(zone.events.count, stop == .published ? 1 : 0)
        }
        try await a.close()
        let reopened = try open(root, 1)
        try await zone.send(reopened)
        XCTAssertEqual(zone.events.count, 1)
        XCTAssertEqual(zone.uploads, 1)
        let b = try open(folder(), 2)
        let data = try XCTUnwrap(zone.assets[first.asset.id])
        zone.assets[first.asset.id] = Data(data.dropLast())
        do { try await zone.fetch(b); XCTFail() } catch ReceiptStoreError.authenticationFailed {}
        let empty = try await b.receipts()
        XCTAssertTrue(empty.isEmpty)
        zone.assets[first.asset.id] = data
        zone.events.append(zone.events[0])
        try await zone.fetch(b)
        let result = try await b.receipts()
        XCTAssertEqual(result, [first])
        let restored = try await b.originalImage(receiptID: first.id)
        XCTAssertTrue(restored == original)
        let files = try FileManager.default.contentsOfDirectory(atPath: zone.directory.path)
        XCTAssertTrue(files.isEmpty)
    }

    func testConcurrentEditPausesWithoutOverwritingLocalHistory() async throws {
        let zone = try OfflineZone(directory: folder())
        let a = try open(folder(), 1), b = try open(folder(), 2)
        _ = try await a.startOfflineReplica(scope: zone.scope)
        let first = try await create(a)
        try await zone.send(a)
        try await zone.fetch(b)
        for store in [a, b] {
            _ = try await store.revise(id: first.id, expectedRevision: first.current.id, fields: first.current.fields)
        }
        let local = try await b.receipt(id: first.id)
        try await zone.send(a)
        do { try await zone.fetch(b); XCTFail() } catch ReceiptStoreError.editConflict {}
        let cursor = try await b.startOfflineReplica(scope: zone.scope)
        let pending = try await b.nextReplicaChange(scope: zone.scope)
        XCTAssertEqual(cursor, 1)
        XCTAssertEqual(pending, local)
    }

    func testAtomicRollbackAndRetry() async throws {
        let zone = try OfflineZone(directory: folder())
        let a = try open(folder(), 1)
        _ = try await a.startOfflineReplica(scope: zone.scope)
        let record = try await create(a)
        try await zone.send(a)
        let root = try folder()
        let b = try open(root, 2, fail: .afterReceiptWrite)
        do { try await zone.fetch(b); XCTFail() } catch ReceiptStoreError.injectedFailure {}
        let position = try await b.startOfflineReplica(scope: zone.scope)
        let pending = try await b.nextReplicaChange(scope: zone.scope)
        let records = try await b.receipts()
        XCTAssertEqual(position, 0)
        XCTAssertNil(pending)
        XCTAssertTrue(records.isEmpty)
        try await b.close()
        let reopened = try open(root, 2)
        try await zone.fetch(reopened)
        let restored = try await reopened.receipts()
        XCTAssertEqual(restored, [record])
    }
}
