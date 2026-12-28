import CryptoKit
import XCTest
import zlib
@testable import Sliplet

/// Simulated server survives client restarts. Only complete, authenticated events are visible.
@MainActor private final class OfflineZone {
    enum Stop: Error { case quota, storage, staged, published }
    struct Event {
        let owner, revision, asset: UUID
        let body: Data
    }
    var scope: String { enrollment.scope.binding }
    let enrollment: ReplicaEnrollment
    struct Remote {
        let enrollment: ReplicaEnrollment
        let directory: URL
        let events: [Event]
        let assets: [UUID: URL]
        let removals: [UUID: Data]
        let linked: (generation: UUID, sequence: Int64, payload: Data)?
    }
    var remote: Remote {
        Remote(enrollment: enrollment, directory: directory, events: events, assets: assets,
               removals: removals, linked: linked)
    }
    let cipher: ReceiptStoreCipher
    let directory: URL
    var events: [Event] = []
    // Keep the fake server's encrypted originals off the client heap.
    private(set) var assets: [UUID: URL] = [:]
    var uploads = 0
    private var removals: [UUID: Data] = [:]

    private func reconcileRemovals(_ store: ReceiptStore) async throws {
        for marker in try await store.pendingRemovals(scope: scope) where removals[marker.id] == nil {
            removals[marker.id] = try cipher.seal(JSONEncoder().encode(marker), context: "\(scope)/removed/\(marker.id)")
        }
        for (id, blob) in removals {
            let marker = try JSONDecoder().decode(ReceiptStore.ReplicaRemoval.self,
                from: cipher.open(blob, context: "\(scope)/removed/\(id)"))
            guard marker.id == id else { throw ReceiptStoreError.authenticationFailed }
            try await store.applyRemoval(scope: scope, marker: marker)
        }
    }

    init(remote: Remote, expected: ReplicaEnrollment.Scope, recovery: Data) throws {
        enrollment = remote.enrollment
        cipher = try enrollment.unlock(expected: expected, recovery: recovery)
        directory = remote.directory
        assets = remote.assets
        events = remote.events
        removals = remote.removals
        linked = remote.linked
    }

    init(directory: URL, recovery: Data = ReplicaEnrollment.recoveryCode()) throws {
        self.directory = directory.appendingPathComponent("staging", isDirectory: true)
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: false)
        let scope = ReplicaEnrollment.Scope(account: UUID(), library: UUID(), generation: UUID())
        enrollment = try ReplicaEnrollment(scope: scope, recovery: recovery, confirmation: recovery)
        cipher = try enrollment.unlock(expected: scope, recovery: recovery)
    }

    func read(_ event: Event) throws -> (ReceiptRecord, Data) {
        let context = "\(scope)/receipt/\(event.owner)/\(event.revision)"
        let record = try JSONDecoder().decode(ReceiptRecord.self, from: cipher.open(event.body, context: context))
        guard record.id == event.owner, record.revisions.last?.id == event.revision,
              record.asset.id == event.asset, let file = assets[event.asset] else { throw ReceiptStoreError.invalidAsset }
        let bytes = try cipher.open(Data(contentsOf: file), context: "\(scope)/asset/\(event.owner)/\(event.asset)")
        guard record.asset.byteCount == bytes.count, record.asset.sha256 == Data(SHA256.hash(data: bytes))
        else { throw ReceiptStoreError.invalidAsset }
        return (record, bytes)
    }

    func send(_ store: ReceiptStore, stop: Stop? = nil) async throws {
        if stop == .quota { throw Stop.quota }
        try await reconcileRemovals(store)
        while let record = try await store.nextReplicaChange(scope: scope) {
            let id = record.id, revision = record.current.id, asset = record.asset.id
            guard removals[id] == nil else { throw ReceiptStoreError.editConflict }
            if assets[asset] == nil {
                let bytes = try await store.originalImage(receiptID: id, expectedRevision: revision)
                let file = directory.appendingPathComponent(asset.uuidString)
                defer { try? FileManager.default.removeItem(at: file) }
                let sealed = try cipher.seal(bytes, context: "\(scope)/asset/\(id)/\(asset)")
                if stop == .storage { throw Stop.storage }
                try sealed.write(to: file, options: .atomic)
                let remote = directory.deletingLastPathComponent().appendingPathComponent(asset.uuidString)
                try FileManager.default.moveItem(at: file, to: remote)
                assets[asset] = remote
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

    // One agreed generation per exchange. A second writer cannot replace an unseen version.
    private var linked: (generation: UUID, sequence: Int64, payload: Data)?

    func publishLinks(_ store: ReceiptStore, replacing generation: UUID? = nil) async throws -> UUID {
        let data = try await store.replicaLinks(scope: scope)
        let last = try await store.linkCheckpoint(scope: scope)
        guard linked?.generation == generation, (linked?.sequence ?? 0) == last.sequence else { throw ReceiptStoreError.editConflict }
        let next = UUID(), sequence = last.sequence + 1
        linked = (next, sequence, try cipher.seal(JSONEncoder().encode(data), context: "\(scope)/links/\(sequence)/\(next)"))
        try await store.acceptLinks(scope: scope, incoming: data, sequence: sequence)
        return next
    }

    func fetchLinks(_ store: ReceiptStore) async throws {
        guard let linked else { return }
        let decoded = try cipher.open(linked.payload, context: "\(scope)/links/\(linked.sequence)/\(linked.generation)")
        try await store.acceptLinks(scope: scope, incoming: JSONDecoder().decode(ReceiptStore.ReplicaLinks.self, from: decoded), sequence: linked.sequence)
    }

    func fetch(_ store: ReceiptStore, limit: Int = .max) async throws {
        let cursor = try await store.startOfflineReplica(scope: scope)
        try await reconcileRemovals(store)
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

    func testRecoveryIntoNewStoreWithoutSourceDevice() async throws {
        let code = ReplicaEnrollment.recoveryCode()
        let wrong = ReplicaEnrollment.recoveryCode()
        func seed() async throws -> (OfflineZone.Remote, UUID, Data) {
            let source = try open(folder(), 1)
            let writer = try OfflineZone(directory: folder(), recovery: code)
            _ = try await source.startOfflineReplica(scope: writer.scope)
            let receipt = try await create(source)
            let retired = try await create(source)
            try await writer.send(source)
            try await source.delete(id: retired.id)
            _ = try await source.setNote(id: receipt.id, expectedNote: nil, note: "Fictional recovery")
            _ = try await source.revise(id: receipt.id, expectedRevision: receipt.current.id, fields: receipt.current.fields)
            try await writer.send(source)
            _ = try await writer.publishLinks(source)
            try await source.close()
            return (writer.remote, receipt.id, receipt.asset.sha256)
        }
        let (remote, id, digest) = try await seed()
        let scope = remote.enrollment.scope
        XCTAssertThrowsError(try ReplicaEnrollment(scope: scope, recovery: code, confirmation: wrong))
        XCTAssertThrowsError(try OfflineZone(remote: remote, expected: scope, recovery: wrong))
        XCTAssertThrowsError(try OfflineZone(remote: remote, expected: .init(account: UUID(),
            library: scope.library, generation: scope.generation), recovery: code))
        XCTAssertThrowsError(try OfflineZone(remote: remote, expected: .init(account: scope.account,
            library: scope.library, generation: UUID()), recovery: code))
        let reader = try OfflineZone(remote: remote, expected: scope, recovery: code)
        let root = try folder()
        let destination = try open(root, 3)
        try await reader.fetch(destination)
        try await reader.fetchLinks(destination)
        try await destination.close()
        let fresh = try open(root, 3)
        try await reader.fetch(fresh)
        try await reader.fetchLinks(fresh)
        let rows = try await fresh.receipts()
        XCTAssertEqual(rows.map(\.id), [id])
        XCTAssertEqual(rows.first?.revisions.count, 2)
        XCTAssertEqual(rows.first?.note, "Fictional recovery")
        let bytes = try await fresh.originalImage(receiptID: id)
        XCTAssertEqual(Data(SHA256.hash(data: bytes)), digest)
    }

    func testDurableLinksRejectReplayAndRetainLocalEdits() async throws {
        let zone = try OfflineZone(directory: folder())
        let root = try folder(), source = try open(folder(), 1), peer = try open(root, 2)
        _ = try await source.startOfflineReplica(scope: zone.scope)
        let receipt = try await create(source)
        _ = try await source.setNote(id: receipt.id, expectedNote: nil, note: "First")
        try await zone.send(source)
        let first = try await zone.publishLinks(source)
        try await zone.fetch(peer)
        try await zone.fetchLinks(peer)
        let prior = try await peer.linkCheckpoint(scope: zone.scope)
        XCTAssertEqual(prior.sequence, 1)
        try await peer.close()
        _ = try await source.setNote(id: receipt.id, expectedNote: "First", note: "Second")
        let second = try await zone.publishLinks(source, replacing: first)
        let failed = try open(root, 2, fail: .beforeCommit)
        do { try await zone.fetchLinks(failed); XCTFail() } catch ReceiptStoreError.injectedFailure {}
        let stale = try await failed.linkCheckpoint(scope: zone.scope)
        XCTAssertEqual(stale.sequence, 1)
        let old = try await failed.receipt(id: receipt.id)
        XCTAssertEqual(old?.note, "First")
        try await failed.close()
        let reopened = try open(root, 2)
        try await zone.fetchLinks(reopened)
        let current = try await reopened.linkCheckpoint(scope: zone.scope)
        XCTAssertEqual(current.sequence, 2)
        for sequence in [1, 2] {
            do { try await reopened.acceptLinks(scope: zone.scope, incoming: prior.snapshot, sequence: Int64(sequence)); XCTFail() }
            catch ReceiptStoreError.editConflict {}
        }
        _ = try await reopened.setNote(id: receipt.id, expectedNote: "Second", note: "Local")
        try await zone.fetchLinks(reopened)
        _ = try await source.setNote(id: receipt.id, expectedNote: "Second", note: "Remote")
        _ = try await zone.publishLinks(source, replacing: second)
        do { try await zone.fetchLinks(reopened); XCTFail() } catch ReceiptStoreError.editConflict {}
        try await source.delete(id: receipt.id)
        try await zone.send(source)
        try await zone.fetch(reopened)
        let kept = try await reopened.receipt(id: receipt.id)
        XCTAssertEqual(kept?.note, "Local")
        let reviews = try await reopened.replicaReviews(scope: zone.scope, id: receipt.id)
        XCTAssertNotNil(reviews.first?.removed)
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
        let original = try paddedPNG(SyntheticFixture.imageData(), index: 0, size: 16 * 1024 * 1024)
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
        let remote = try XCTUnwrap(zone.assets[first.asset.id])
        let data = try Data(contentsOf: remote)
        try Data(data.dropLast()).write(to: remote, options: .atomic)
        do { try await zone.fetch(b); XCTFail() } catch ReceiptStoreError.authenticationFailed {}
        let empty = try await b.receipts()
        XCTAssertTrue(empty.isEmpty)
        try data.write(to: remote, options: .atomic)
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
        try await zone.fetch(b)
        let reviews = try await b.replicaReviews(scope: zone.scope, id: first.id)
        let remote = try await a.receipt(id: first.id)
        XCTAssertEqual(reviews.first?.incoming, remote)
        XCTAssertEqual(reviews.first?.local, local)
        let cursor = try await b.startOfflineReplica(scope: zone.scope)
        let pending = try await b.nextReplicaChange(scope: zone.scope)
        XCTAssertEqual(cursor, 2)
        XCTAssertNil(pending)
        let unchanged = try await b.receipt(id: first.id)
        XCTAssertEqual(unchanged, local)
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

    func testRetirementBeforeReplayAndStaleRestore() async throws {
        let zone = try OfflineZone(directory: folder())
        let a = try open(folder(), 1), b = try open(folder(), 2)
        _ = try await a.startOfflineReplica(scope: zone.scope)
        let record = try await create(a)
        try await zone.send(a)
        try await zone.fetch(b)
        let entry = try await a.moveToTrash(record, permit: ReceiptOperationPermit())
        try await a.changeTrash(entry, action: .erase, permit: ReceiptOperationPermit())
        try await zone.send(a)
        try await zone.fetch(b)
        let trash = try await b.recentlyDeleted(permit: ReceiptOperationPermit())
        XCTAssertEqual(trash.map(\.id), [record.id])
        let retired = try XCTUnwrap(trash.first)
        do { try await b.changeTrash(retired, action: .restore, permit: ReceiptOperationPermit()); XCTFail() }
        catch ReceiptStoreError.editConflict {}
        let fresh = try open(folder(), 3)
        try await zone.fetch(fresh)
        let records = try await fresh.receipts()
        XCTAssertTrue(records.isEmpty)
        try await zone.send(fresh)
        XCTAssertEqual(zone.events.count, 1)
    }

    func testLateEditAndPauseAcrossReopen() async throws {
        let zone = try OfflineZone(directory: folder())
        let root = try folder()
        let a = try open(folder(), 1), b = try open(root, 2)
        _ = try await a.startOfflineReplica(scope: zone.scope)
        let record = try await create(a)
        try await zone.send(a)
        try await zone.fetch(b)
        do { _ = try await b.startOfflineReplica(scope: "other"); XCTFail() }
        catch ReceiptStoreError.authenticationFailed {}
        try await a.delete(id: record.id)
        try await zone.send(a)
        let edit = try await b.revise(id: record.id, expectedRevision: record.current.id, fields: record.current.fields)
        try await b.close()
        let late = try open(root, 2)
        do { try await late.resumeReplica(scope: "other"); XCTFail() } catch ReceiptStoreError.authenticationFailed {}
        do { try await zone.send(late); XCTFail() } catch ReceiptStoreError.authenticationFailed {}
        try await late.resumeReplica(scope: zone.scope)
        try await zone.send(late)
        try await zone.fetch(late)
        let reviews = try await late.replicaReviews(scope: zone.scope, id: record.id)
        XCTAssertEqual(reviews.count, 1)
        XCTAssertEqual(reviews.first?.local, edit)
        XCTAssertEqual(reviews.first?.removed?.id, record.id)
        XCTAssertEqual(zone.events.count, 1)
    }

    func testPurchaseGroupsScopedReplayConflictAndUndo() async throws {
        let zone = try OfflineZone(directory: folder())
        let a = try open(folder(), 1), b = try open(folder(), 2), c = try open(folder(), 3)
        _ = try await a.startOfflineReplica(scope: zone.scope)
        var records = [ReceiptRecord]()
        for i in 0..<3 {
            let (image, original, draft) = SyntheticSearchPreview.fixture(i, organized: true)
            records.append(try await a.create(extraction: original, originalImage: image, mediaType: "image/png",
                                              correction: draft.fields, review: .sourceReviewed))
        }
        let items = records.map { PurchaseEvidence(record: $0, lineID: $0.current.fields.items[0].id) }
        let other = records.prefix(2).map { PurchaseEvidence(record: $0, lineID: $0.current.fields.items[1].id) }
        let group = PurchaseGroupChoice(id: UUID(), members: items, verdict: .sameProduct)
        let blocked = PurchaseGroupChoice(id: UUID(), members: other, verdict: .differentProduct)
        let change = PurchaseGroupChange(choices: [group, blocked],
            records: Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) }))
        let after = try await a.applyPurchaseGroups(change)
        let undo = try XCTUnwrap(change.undo(after: after))
        let first = records[0].id, second = records[1].id
        try await zone.send(a)
        let generation = try await zone.publishLinks(a)
        let published = try await a.replicaLinks(scope: zone.scope)
        try await zone.fetch(b, limit: 1)
        do { try await zone.fetchLinks(b); XCTFail() } catch ReceiptStoreError.editConflict {}
        try await zone.fetch(b)
        var malformed = published
        malformed.scope = UUID().uuidString
        do { try await b.acceptLinks(scope: zone.scope, incoming: malformed, sequence: 3); XCTFail() }
        catch ReceiptStoreError.authenticationFailed {}
        malformed = published
        malformed.details[first]?.purchases?.decisions = []
        do { try await b.acceptLinks(scope: zone.scope, incoming: malformed, sequence: 3); XCTFail() }
        catch ReceiptStoreError.editConflict {}
        malformed = published
        malformed.details[first]?.purchases?.memberships = [.init(id: UUID(), member: items[0])]
        do { try await b.acceptLinks(scope: zone.scope, incoming: malformed, sequence: 3); XCTFail() }
        catch ReceiptStoreError.editConflict {}
        let untouched = try await b.replicaLinks(scope: zone.scope)
        XCTAssertTrue(untouched.details.isEmpty)
        try await zone.fetchLinks(b)
        try await zone.fetchLinks(b)
        let replay = try await b.replicaLinks(scope: zone.scope)
        XCTAssertEqual(replay, published)
        try await zone.fetch(c)
        try await zone.fetchLinks(c)
        let split = try await b.savePurchaseLink(first: items[0], second: items[1],
            expectedFirstLinks: after[first]?.purchaseLinks?.id, expectedSecondLinks: after[second]?.purchaseLinks?.id,
            verdict: .differentProduct, separateSecond: true)
        XCTAssertTrue(split[1].purchaseLinks?.retired?.contains(group.id) == true)
        _ = try await a.applyPurchaseGroups(undo)
        _ = try await zone.publishLinks(a, replacing: generation)
        do { try await zone.fetchLinks(b); XCTFail() } catch ReceiptStoreError.editConflict {}
        let retained = try await b.receipt(id: second)
        XCTAssertEqual(retained?.purchaseLinks, split[1].purchaseLinks)
        try await zone.fetchLinks(c)
        try await zone.fetchLinks(c)
        let cleared = try await c.replicaLinks(scope: zone.scope)
        XCTAssertEqual(cleared.details[first]?.purchases?.retired, [group.id, blocked.id])
        XCTAssertEqual(cleared.details[first]?.purchases?.undoOf, after[first]?.purchaseLinks?.id)
        do { try await c.acceptLinks(scope: zone.scope, incoming: published, sequence: 3); XCTFail() }
        catch ReceiptStoreError.editConflict {}
    }

    func testRetiredPurchaseCannotRejoinGroupOnReplayOrFreshDevice() async throws {
        let zone = try OfflineZone(directory: folder())
        let source = try open(folder(), 1), peer = try open(folder(), 2), fresh = try open(folder(), 3)
        _ = try await source.startOfflineReplica(scope: zone.scope)
        var records = [ReceiptRecord]()
        for index in 0..<2 {
            let (image, extraction, draft) = SyntheticSearchPreview.fixture(index, organized: true)
            records.append(try await source.create(extraction: extraction, originalImage: image, mediaType: "image/png",
                                                   correction: draft.fields, review: .sourceReviewed))
        }
        let items = records.map { PurchaseEvidence(record: $0, lineID: $0.current.fields.items[0].id) }
        let group = PurchaseGroupChoice(id: UUID(), members: items, verdict: .sameProduct)
        let saved = try await source.applyPurchaseGroups(.init(choices: [group],
            records: Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })))
        let left = records[0].id, right = records[1].id
        _ = try await source.savePurchaseLink(first: items[0], second: items[1],
            expectedFirstLinks: saved[left]?.purchaseLinks?.id, expectedSecondLinks: saved[right]?.purchaseLinks?.id,
            verdict: .sameProduct)
        try await zone.send(source)
        let generation = try await zone.publishLinks(source)
        try await zone.fetch(peer)
        try await zone.fetchLinks(peer)
        let before = try await peer.replicaLinks(scope: zone.scope)
        XCTAssertEqual(before.details[left]?.purchases?.decisions.first?.verdict, .sameProduct)
        try await source.delete(id: right)
        try await zone.send(source)
        _ = try await zone.publishLinks(source, replacing: generation)
        try await zone.fetch(peer)
        try await zone.fetchLinks(peer)
        try await zone.fetch(fresh)
        try await zone.fetchLinks(fresh)
        for client in [peer, fresh] {
            let remaining = try await client.receipts()
            XCTAssertEqual(remaining.map(\.id), [left])
            XCTAssertTrue(PurchaseHistoryEntry.entries(for: items[0].endpoint, in: remaining).isEmpty)
            do { try await client.acceptLinks(scope: zone.scope, incoming: before, sequence: 3); XCTFail() }
            catch ReceiptStoreError.editConflict {}
        }
    }

    func testReplicaDoesNotSendCloudResponseOrReplaceLocalOriginal() async throws {
        let zone = try OfflineZone(directory: folder())
        let a = try open(folder(), 1), b = try open(folder(), 2)
        _ = try await a.startOfflineReplica(scope: zone.scope)
        let fixture = SplitFixture.record(amounts: [100])
        let original = ReceiptExtraction(capturedAt: Date(), recognizer: "Fictional", recognizerVersion: "1",
            parser: ReceiptModelPayload.jsonParser, parserVersion: "1", rawOCR: [],
            rawParserOutput: Data("fictional-private-response".utf8), fields: fixture.current.fields, issues: [])
        let source = try await a.create(extraction: original, originalImage: SyntheticFixture.imageData(), mediaType: "image/png")
        try await zone.send(a)
        try await zone.fetch(b)
        let copy = try await b.receipt(id: source.id)
        XCTAssertEqual(copy?.original.rawParserOutput, Data())
        let local = try await a.receipt(id: source.id)
        XCTAssertEqual(local?.original, original)
    }

    func testDeletedRefundDoesNotBlockItemUpdatesOnExistingAndFreshPeers() async throws {
        let zone = try OfflineZone(directory: folder())
        let a = try open(folder(), 1), b = try open(folder(), 2), fresh = try open(folder(), 3)
        _ = try await a.startOfflineReplica(scope: zone.scope)
        let fixture = SplitFixture.record(amounts: [500])
        let purchase = try await a.create(extraction: fixture.original, originalImage: SyntheticFixture.imageData(),
            mediaType: "image/png", correction: fixture.current.fields, review: .sourceReviewed)
        let credit = SplitFixture.record(amounts: [-100])
        let image = try XCTUnwrap(Bundle.main.url(forResource: "sample-receipt", withExtension: "png"))
        let refund = try await a.create(extraction: credit.original, originalImage: Data(contentsOf: image),
            mediaType: "image/png", correction: credit.current.fields, review: .sourceReviewed)
        _ = try await a.saveRefundLink(refund: refund, change: .link(to: purchase), permit: ReceiptOperationPermit())
        let line = purchase.current.fields.items[0].id
        let care = ReceiptItemCare(lineID: line, status: .partial, note: "Fixture return",
                                   refundID: refund.id, refundAssetID: refund.asset.id)
        _ = try await a.setItemCare(receipt: purchase, value: care)
        try await zone.send(a)
        let first = try await zone.publishLinks(a)
        try await zone.fetch(b)
        try await zone.fetchLinks(b)
        try await a.delete(id: refund.id)
        _ = try await a.setNote(id: purchase.id, expectedNote: nil, note: "After deletion")
        try await zone.send(a)
        _ = try await zone.publishLinks(a, replacing: first)
        for peer in [b, fresh] {
            try await zone.fetch(peer)
            try await zone.fetchLinks(peer)
            let records = try await peer.receipts()
            XCTAssertEqual(records.map(\.id), [purchase.id])
            XCTAssertEqual(records.first?.note, "After deletion")
            XCTAssertEqual(records.first?.care(for: line)?.status, .partial)
            XCTAssertEqual(records.first?.care(for: line)?.note, care.note)
            XCTAssertNil(records.first?.care(for: line)?.refundID)
            XCTAssertNil(records.first?.care(for: line)?.refundAssetID)
        }
    }

    func testLinkedDataIsAtomicAndSchedulesStayLocal() async throws {
        let zone = try OfflineZone(directory: folder())
        let a = try open(folder(), 1), b = try open(folder(), 2)
        _ = try await a.startOfflineReplica(scope: zone.scope)
        let fixture = SplitFixture.record(amounts: [101, 200], adjustments: [(.tax, 3)])
        let purchase = try await a.create(extraction: fixture.original, originalImage: SyntheticFixture.imageData(),
            mediaType: "image/png", correction: fixture.current.fields, review: .sourceReviewed)
        let plan = SplitFixture.plan(purchase, owners: [[SplitFixture.a], [SplitFixture.b, SplitFixture.c]])
        let split = try await a.saveSplit(id: purchase.id, expectedRevision: purchase.current.id,
                                          expectedPlan: nil, plan: plan, finalize: true)
        let other = SplitFixture.record(amounts: [-100])
        let image = try XCTUnwrap(Bundle.main.url(forResource: "sample-receipt", withExtension: "png"))
        let refund = try await a.create(extraction: other.original, originalImage: Data(contentsOf: image),
            mediaType: "image/png", correction: other.current.fields, review: .sourceReviewed)
        _ = try await a.saveRefundLink(refund: refund, change: .link(to: split), permit: ReceiptOperationPermit())
        _ = try await a.changeWalletCollections(.create(id: UUID(), title: "Test", color: .black, receipts: [purchase.id]))
        _ = try await a.addShoppingPurchase(.init(receiptID: purchase.id, lineID: purchase.current.fields.items[0].id))
        let deadline = try ReceiptDate(year: 2031, month: 3, day: 8)
        try await a.setReturnReminder(.init(token: UUID(), returnBy: deadline, notifyAt: .distantFuture), for: purchase.id)
        let alert = ReceiptReturnReminder(token: UUID(), returnBy: deadline, notifyAt: .distantFuture, isWarranty: true)
        let care = ReceiptItemCare(lineID: purchase.current.fields.items[0].id, status: .partial,
                                   warranty: alert, note: "Fixture coverage", refundID: refund.id, refundAssetID: refund.asset.id)
        _ = try await a.setItemCare(receipt: split, value: care)
        try await zone.send(a)
        let generation = try await zone.publishLinks(a)
        try await zone.fetch(b, limit: 1)
        do { try await zone.fetchLinks(b); XCTFail() } catch ReceiptStoreError.editConflict {}
        try await zone.fetch(b)
        let expected = try await a.replicaLinks(scope: zone.scope)
        var corrupt = expected
        corrupt.details[refund.id]?.refund = ReceiptRefundLink(purchase: refund)
        do { try await b.acceptLinks(scope: zone.scope, incoming: corrupt, sequence: 3); XCTFail() }
        catch ReceiptStoreError.editConflict {}
        let before = try await b.replicaLinks(scope: zone.scope)
        XCTAssertTrue(before.details.isEmpty && before.wallets.isEmpty && before.shopping.items.isEmpty)
        try await zone.fetchLinks(b)
        try await zone.fetchLinks(b)
        let copied = try await b.replicaLinks(scope: zone.scope)
        XCTAssertEqual(copied, expected)
        let copy = try await b.receipt(id: purchase.id)
        let received = try XCTUnwrap(copy?.care(for: care.lineID))
        XCTAssertTrue(received.matches(refund))
        XCTAssertEqual(received.note, care.note)
        XCTAssertEqual(received.status, .partial)
        XCTAssertNotEqual(received.warranty?.token, alert.token)
        XCTAssertNil(received.warranty?.notifyAt)
        XCTAssertFalse(try JSONEncoder().encode(copied).contains(Data(alert.token.uuidString.utf8)))
        let reminders = try await b.returnReminders()
        XCTAssertEqual(reminders[purchase.id]?.returnBy, deadline)
        XCTAssertNil(reminders[purchase.id]?.notifyAt)
        _ = try await b.changeShoppingList(.insert(.init(name: "Local"), at: 0))
        _ = try await a.changeShoppingList(.insert(.init(name: "Remote"), at: 0))
        _ = try await zone.publishLinks(a, replacing: generation)
        do { try await zone.fetchLinks(b); XCTFail() } catch ReceiptStoreError.editConflict {}
        do { _ = try await zone.publishLinks(b, replacing: generation); XCTFail() } catch ReceiptStoreError.editConflict {}
        let kept = try await b.shoppingList()
        XCTAssertEqual(kept.items.first?.name, "Local")
    }

    func testIndependentArchiveStillWorksButDoesNotResurrectRetiredIdentity() async throws {
        let zone = try OfflineZone(directory: folder())
        let a = try open(folder(), 1), clean = try open(folder(), 2)
        _ = try await a.startOfflineReplica(scope: zone.scope)
        let record = try await create(a)
        let file = try folder().appendingPathComponent("test.slipletbackup")
        let permit = ReceiptOperationPermit(), password = "fictional-offline-archive"
        _ = try await a.exportBackup(to: file, password: password, permit: permit)
        try await zone.send(a)
        let peer = try open(folder(), 3)
        try await zone.fetch(peer)
        try await peer.delete(id: record.id)
        try await zone.send(peer)
        try await zone.fetch(a)
        let hidden = try await a.receipts()
        XCTAssertTrue(hidden.isEmpty)
        let retired = try await a.recentlyDeleted(permit: permit)
        try await a.changeTrash(XCTUnwrap(retired.first), action: .erase, permit: permit)
        let prepared = try await ReceiptBackupPreparation.prepare(url: file, password: password, permit: permit)
        let blocked = try await a.previewBackup(prepared, permit: permit)
        XCTAssertEqual(blocked.conflicts, 1)
        XCTAssertEqual(blocked.added, 0)
        _ = try await a.mergeBackup(prepared, expected: blocked, permit: permit)
        let active = try await a.receipts()
        XCTAssertTrue(active.isEmpty)
        let separate = try await ReceiptBackupPreparation.prepare(url: file, password: password, permit: permit)
        let preview = try await clean.previewBackup(separate, permit: permit)
        _ = try await clean.mergeBackup(separate, expected: preview, permit: permit)
        let restored = try await clean.receipts()
        XCTAssertEqual(restored, [record])
    }

    func testDifferentZoneCannotReadOrPublishBeforeExplicitResume() async throws {
        let first = try OfflineZone(directory: folder()), other = try OfflineZone(directory: folder())
        let a = try open(folder(), 1), b = try open(folder(), 2)
        try await first.fetch(a)
        try await other.fetch(b)
        let saved = try await create(a)
        _ = try await create(b)
        try await other.send(b)
        do { try await other.fetch(a); XCTFail() } catch ReceiptStoreError.authenticationFailed {}
        do { try await other.send(a); XCTFail() } catch ReceiptStoreError.authenticationFailed {}
        do { _ = try await other.publishLinks(a); XCTFail() } catch ReceiptStoreError.authenticationFailed {}
        do { try await first.send(a); XCTFail() } catch ReceiptStoreError.authenticationFailed {}
        XCTAssertEqual(other.events.count, 1)
        XCTAssertEqual(other.uploads, 1)
        XCTAssertTrue(first.events.isEmpty)
        let local = try await a.receipts()
        XCTAssertTrue(local == [saved])
        try await a.resumeReplica(scope: first.scope)
        try await first.send(a)
        XCTAssertEqual(first.events.count, 1)
        XCTAssertTrue(first.events.first?.owner == saved.id)
    }

    // Add a private ancillary chunk before IEND. Trailing bytes after IEND
    // trigger ImageIO diagnostics and distort timing on the simulator.
    private func paddedPNG(_ image: Data, index: UInt8, size: Int) throws -> Data {
        guard image.count >= 12, image.suffix(8).prefix(4) == Data("IEND".utf8) else {
            throw ReceiptStoreError.invalidAsset
        }
        var chunk = Data("slPt".utf8)
        chunk.append(Data(repeating: index, count: size - 12))
        let crc = chunk.withUnsafeBytes { raw in
            UInt32(crc32(0, raw.bindMemory(to: Bytef.self).baseAddress, uInt(raw.count)))
        }
        var result = image.dropLast(12)
        withUnsafeBytes(of: UInt32(size - 12).bigEndian) { result.append(contentsOf: $0) }
        result.append(chunk)
        withUnsafeBytes(of: crc.bigEndian) { result.append(contentsOf: $0) }
        result.append(image.suffix(12))
        return result
    }

    func testLargeLibraryAcceptance() async throws {
        let count = 256
        let zone = try OfflineZone(directory: folder())
        let a = try open(folder(), 1), root = try folder()
        let initial = try open(root, 2)
        let image = try SyntheticFixture.imageData()
        let fixture = SplitFixture.record(amounts: [101, 200], adjustments: [(.tax, 3)])
        var fields = fixture.current.fields
        fields.merchant = "SlipletAcceptancePrivateCanary"
        var expected = [UUID: ReceiptRecord]()
        var ids = [UUID]()
        let started = ProcessInfo.processInfo.systemUptime
        for index in 0..<count {
            let bytes = try paddedPNG(image, index: UInt8(index), size: 1024 * 1024)
            let record = try await a.create(extraction: fixture.original, originalImage: bytes,
                                            mediaType: "image/png", correction: fields)
            expected[record.id] = record
            ids.append(record.id)
        }
        let seeded = ProcessInfo.processInfo.systemUptime
        _ = try await a.startOfflineReplica(scope: zone.scope)
        try await zone.send(a)
        try await zone.fetch(initial, limit: count / 2)
        try await initial.close()
        let b = try open(root, 2)
        try await zone.fetch(b)
        try await zone.fetch(a)
        let merged = ProcessInfo.processInfo.systemUptime
        for index in 0..<32 {
            let old = try XCTUnwrap(expected[ids[index]])
            fields.merchant = "SlipletAcceptancePrivateCanary-\(index)"
            let writer = index.isMultiple(of: 2) ? a : b
            expected[old.id] = try await writer.revise(id: old.id, expectedRevision: old.current.id, fields: fields)
        }
        try await zone.send(a)
        try await zone.send(b)
        try await zone.fetch(b)
        try await zone.fetch(a)
        let updated = ProcessInfo.processInfo.systemUptime
        _ = try await a.changeWalletCollections(.create(id: UUID(), title: "AcceptanceWalletCanary",
            color: .black, receipts: Set(ids.prefix(64))))
        _ = try await zone.publishLinks(a)
        try await zone.fetchLinks(b)
        let left = try await a.replicaLinks(scope: zone.scope)
        let right = try await b.replicaLinks(scope: zone.scope)
        XCTAssertTrue(left == right && right.wallets.first?.receipts == Set(ids.prefix(64)))
        XCTAssertEqual(zone.events.count, count + 32)
        XCTAssertEqual(zone.uploads, count)
        for store in [a, b] {
            try await zone.fetch(store)
            let records = try await store.receipts()
            XCTAssertEqual(records.count, count)
            XCTAssertEqual(Set(records.map(\.id)).count, count)
            for record in records {
                XCTAssertTrue(expected[record.id] == record)
                let original = try await store.originalImage(receiptID: record.id)
                XCTAssertTrue(Data(SHA256.hash(data: original)) == expected[record.id]?.asset.sha256)
            }
            let pending = try await store.nextReplicaChange(scope: zone.scope)
            XCTAssertNil(pending)
        }
        let end = ProcessInfo.processInfo.systemUptime
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return XCTFail("Peak RSS unavailable") }
        print("P41-07 count=\(count) bytes=\(count * (image.count + 1024 * 1024)) seed=\(seeded-started) merge=\(merged-seeded) edits=\(updated-merged) verify=\(end-updated) peakRSS=\(usage.ru_maxrss)")
    }
}
