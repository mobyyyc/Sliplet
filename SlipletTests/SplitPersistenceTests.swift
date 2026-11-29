import XCTest
import Foundation
@testable import Sliplet

@MainActor final class SplitPersistenceTests: XCTestCase {
    private struct Key: ReceiptStoreKeyProvider {
        func loadKey() throws -> Data? { Data(repeating: 0x56, count: 32) }
        func createKey() throws -> Data { Data(repeating: 0x56, count: 32) }
    }
    private func directory() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("T06-fictional-" + UUID().uuidString) }
    private func create(_ store: ReceiptStore, review: ReceiptRevision.Review = .sourceReviewed) async throws -> ReceiptRecord {
        let fixture = SplitFixture.record(amounts: [101, 200], adjustments: [(.tax, 3)])
        return try await store.create(extraction: fixture.original, originalImage: SyntheticFixture.imageData(), mediaType: "image/png", correction: fixture.current.fields, review: review)
    }
    func testEncryptedRestartLegacyDecodeDeletionAndEditInvalidation() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let record = try await create(store)
        XCTAssertNil(record.splitPlan)
        let legacy = try JSONDecoder().decode(ReceiptRecord.self, from: JSONEncoder().encode(record)); XCTAssertNil(legacy.splitPlan)
        var plan = SplitFixture.plan(record, owners: [[SplitFixture.a], [SplitFixture.b, SplitFixture.c]])
        plan.materializeAppearance()
        plan.participants[0].color = .rose
        let saved = try await store.saveSplit(id: record.id, expectedRevision: record.current.id, expectedPlan: nil, plan: plan, finalize: true)
        XCTAssertEqual(saved.revisions, record.revisions); XCTAssertEqual(saved.original, record.original); XCTAssertEqual(saved.updatedAt, record.updatedAt)
        XCTAssertEqual(saved.splitPlan?.finalizedRevision, record.current.id)
        try await store.close()
        let raw = try Data(contentsOf: url.appendingPathComponent("receipts.sqlite"))
        for privateText in ["Fictional Alex", "Fictional Blair", "participants", "assignments", "finalizedRevision"] { XCTAssertNil(raw.range(of: Data(privateText.utf8))) }
        let reopened = try ReceiptStore(directory: url, keyProvider: Key())
        let loaded = try await reopened.receipt(id: saved.id)
        XCTAssertEqual(loaded, saved)
        XCTAssertTrue(try ReceiptSplitEngine.summary(saved, plan: XCTUnwrap(saved.splitPlan)).contains("CAD 3.04"))
        var fields = saved.current.fields
        fields.items[0].amount = .init(minorUnits: 102, currency: .cad); fields.total = .init(minorUnits: 305, currency: .cad)
        let edited = try await reopened.revise(id: saved.id, expectedRevision: saved.current.id, fields: fields, review: .sourceReviewed)
        let rebased = try XCTUnwrap(edited.splitPlan)
        XCTAssertNil(rebased.finalizedRevision); XCTAssertEqual(rebased.assignments, plan.assignments); XCTAssertFalse(rebased.policies[0].accepted)
        XCTAssertThrowsError(try ReceiptSplitEngine.summary(edited, plan: rebased))
        var confirmed = rebased; confirmed.policies[0].accepted = true
        XCTAssertEqual(try ReceiptSplitEngine.compute(edited, plan: confirmed).total, 305)
        fields.items.removeFirst(); fields.total = .init(minorUnits: 203, currency: .cad)
        let removed = try await reopened.revise(id: saved.id, expectedRevision: edited.current.id, fields: fields, review: .sourceReviewed)
        XCTAssertEqual(removed.splitPlan?.assignments.count, 1)
        fields.items.append(.init(id: UUID(), description: "NEW FICTIONAL", sku: nil, quantity: nil, unitPrice: nil, amount: .init(minorUnits: 1, currency: .cad), taxMarker: nil, sourceLineIDs: [])); fields.total = .init(minorUnits: 204, currency: .cad)
        let added = try await reopened.revise(id: saved.id, expectedRevision: removed.current.id, fields: fields, review: .sourceReviewed)
        XCTAssertNil(added.splitPlan?.assignments[fields.items.last!.id])
        XCTAssertThrowsError(try ReceiptSplitEngine.compute(added, plan: XCTUnwrap(added.splitPlan)))
        try await reopened.delete(id: saved.id)
        let deleted = try await reopened.receipt(id: saved.id); XCTAssertNil(deleted)
        do { _ = try await reopened.originalImage(receiptID: saved.id); XCTFail("Deleted asset survived") } catch { XCTAssertEqual(error as? ReceiptStoreError, .notFound) }
        try await reopened.close()
    }
    func testChosenTaxPayerSurvivesEncryptedRestart() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let record = try await create(store)
        var plan = SplitFixture.plan(record, owners: [[SplitFixture.a], [SplitFixture.a]])
        plan.policies[0] = .init(id: record.current.fields.adjustments[0].id, method: .equal,
                                target: .selectedPeople, selectedIDs: [SplitFixture.b], accepted: true)
        let saved = try await store.saveSplit(id: record.id, expectedRevision: record.current.id,
                                             expectedPlan: nil, plan: plan, finalize: true)
        try await store.close()
        let reopened = try ReceiptStore(directory: url, keyProvider: Key())
        let reloaded = try await reopened.receipt(id: saved.id)
        let loaded = try XCTUnwrap(reloaded)
        let restored = try XCTUnwrap(loaded.splitPlan)
        XCTAssertEqual(restored.policies, plan.policies)
        XCTAssertFalse(restored.policies[0].sourceConfirmed)
        let result = try ReceiptSplitEngine.compute(loaded, plan: restored)
        XCTAssertEqual(result.totals[SplitFixture.a], 301)
        XCTAssertEqual(result.totals[SplitFixture.b], 3)
        XCTAssertEqual(result.total, 304)
        try await reopened.close()
    }

    func testStaleRevisionStalePlanAndRevokedPermitCannotWrite() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let record = try await create(store), plan = SplitFixture.plan(record)
        let saved = try await store.saveSplit(id: record.id, expectedRevision: record.current.id, expectedPlan: nil, plan: plan, finalize: false)
        do { _ = try await store.saveSplit(id: record.id, expectedRevision: record.current.id, expectedPlan: nil, plan: plan, finalize: true); XCTFail("Stale plan saved") }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .editConflict) }
        do { _ = try await store.saveSplit(id: record.id, expectedRevision: UUID(), expectedPlan: saved.splitPlan?.id, plan: plan, finalize: true); XCTFail("Stale revision saved") }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .editConflict) }
        let permit = ReceiptOperationPermit(); permit.revoke()
        do { _ = try await store.saveSplit(id: record.id, expectedRevision: record.current.id, expectedPlan: saved.splitPlan?.id, plan: plan, finalize: true, permit: permit); XCTFail("Revoked write saved") }
        catch { XCTAssertTrue(error is CancellationError) }
        let loaded = try await store.receipt(id: record.id); XCTAssertEqual(loaded, saved)
        try await store.close()
    }
    func testDraftAndIncompletePlansPersistButCannotFinalize() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let record = try await create(store, review: .draft)
        let saved = try await store.saveSplit(id: record.id, expectedRevision: record.current.id, expectedPlan: nil, plan: ReceiptSplitPlan(), finalize: false)
        XCTAssertNil(saved.splitPlan?.finalizedRevision)
        do { _ = try await store.saveSplit(id: record.id, expectedRevision: record.current.id, expectedPlan: saved.splitPlan?.id, plan: SplitFixture.plan(record), finalize: true); XCTFail("Draft finalized") }
        catch { XCTAssertEqual(error as? SplitError, .receiptNeedsReview) }
        let loaded = try await store.receipt(id: record.id); XCTAssertEqual(loaded, saved)
        try await store.close()
    }
    func testFailedCommitRollsBackSplitWithoutChangingEvidence() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let original = try ReceiptStore(directory: url, keyProvider: Key())
        let record = try await create(original); try await original.close()
        let faulty = try ReceiptStore(directory: url, keyProvider: Key(), fault: { point in if point == .beforeCommit { throw ReceiptStoreError.injectedFailure } })
        do { _ = try await faulty.saveSplit(id: record.id, expectedRevision: record.current.id, expectedPlan: nil, plan: SplitFixture.plan(record), finalize: true); XCTFail("Injected failure committed") } catch { XCTAssertEqual(error as? ReceiptStoreError, .injectedFailure) }
        let unchanged = try await faulty.receipt(id: record.id); XCTAssertEqual(unchanged, record)
        try await faulty.close()
    }
    func testRevocationAtCommitRollsBackSplit() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let original = try ReceiptStore(directory: url, keyProvider: Key())
        let record = try await create(original); try await original.close()
        let permit = ReceiptOperationPermit()
        let store = try ReceiptStore(directory: url, keyProvider: Key(), fault: { point in if point == .beforeCommit { permit.revoke() } })
        do { _ = try await store.saveSplit(id: record.id, expectedRevision: record.current.id, expectedPlan: nil,
            plan: SplitFixture.plan(record), finalize: true, permit: permit); XCTFail("Revocation committed") }
        catch { XCTAssertTrue(error is CancellationError) }
        let restored = try await store.receipt(id: record.id); XCTAssertEqual(restored, record)
        try await store.close()
    }
    func testWorkspaceBackgroundClearsSplitPresentationAndRevokesQueuedWrite() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let record = try await create(store); try await store.close()
        let workspace = ReceiptWorkspace(directory: url, keyProvider: Key())
        workspace.activate(protectedDataAvailable: true)
        for _ in 0..<200 { if workspace.availability == .ready { break }; try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(workspace.availability, .ready)
        workspace.open(record)
        for _ in 0..<200 { if workspace.image != nil { break }; try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(workspace.image)
        workspace.splitVisible = true; workspace.saveSplit(SplitFixture.plan(record), finalize: true)
        workspace.suspend()
        XCTAssertNil(workspace.selected); XCTAssertNil(workspace.image); XCTAssertFalse(workspace.splitVisible); XCTAssertFalse(workspace.saving)
        workspace.activate(protectedDataAvailable: true)
        for _ in 0..<200 { if workspace.availability == .ready { break }; try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(workspace.availability, .ready); XCTAssertNil(workspace.receipts.first?.splitPlan)
        workspace.suspend()
    }
    func testInterruptedReceiptEditRetainsSavedReceiptAndSplitUntilCommit() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let record = try await create(store)
        let saved = try await store.saveSplit(id: record.id, expectedRevision: record.current.id, expectedPlan: nil,
                                              plan: SplitFixture.plan(record), finalize: true)
        let original = try await store.originalImage(receiptID: record.id)
        let incomplete = try await create(store, review: .draft)
        let pending = ReceiptImportCheckpoint(id: UUID(), fromCamera: false, adjustment: .init(),
                                              step: 0, useAI: false, covers: [], review: nil)
        try await store.writePendingImport(pending, original: original)
        try await store.close()
        let workspace = ReceiptWorkspace(directory: url, keyProvider: Key())
        func wait(_ condition: () -> Bool) async throws {
            for _ in 0..<200 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTFail("Workspace did not reach the expected state")
        }
        func openCurrentReceipt() async throws {
            workspace.activate(protectedDataAvailable: true)
            try await wait { workspace.availability == .ready }
            XCTAssertTrue(workspace.hasPendingImport)
            XCTAssertEqual(workspace.activeSavedDrafts.map(\.id), [incomplete.id])
            workspace.open(try XCTUnwrap(workspace.receipts.first { $0.id == record.id }))
            try await wait { workspace.image != nil }
        }
        try await openCurrentReceipt()
        workspace.edit()
        workspace.updateDraft { $0.merchant = "FICTIONAL INTERRUPTED MERCHANT"; $0.lines[0].name = "FICTIONAL INTERRUPTED LINE" }
        workspace.suspend()
        XCTAssertTrue(workspace.draft.merchant.isEmpty)
        try await openCurrentReceipt()
        XCTAssertTrue(workspace.hasSavedEdit)
        XCTAssertEqual(workspace.selected, saved)
        XCTAssertEqual(workspace.image?.bytes, original)
        workspace.edit()
        XCTAssertEqual(workspace.draft.merchant, "FICTIONAL INTERRUPTED MERCHANT")
        XCTAssertEqual(workspace.draft.lines[0].name, "FICTIONAL INTERRUPTED LINE")
        XCTAssertEqual(workspace.takeResumedEditTarget(), .line(record.current.fields.items[0].id))
        XCTAssertFalse(workspace.draft.sourceChecked)
        workspace.finishEditing()
        try await wait { workspace.flow == .detail && !workspace.saving }
        XCTAssertFalse(workspace.hasSavedEdit)
        XCTAssertEqual(workspace.selected, saved)
        workspace.edit()
        workspace.updateDraft { $0.merchant = "FICTIONAL COMMITTED MERCHANT" }
        workspace.save(asDraft: false)
        try await wait { workspace.flow == .detail && !workspace.saving }
        XCTAssertEqual(workspace.selected?.current.fields.merchant, "FICTIONAL COMMITTED MERCHANT")
        XCTAssertNil(workspace.selected?.splitPlan?.finalizedRevision)
        workspace.suspend()
        try await openCurrentReceipt()
        XCTAssertFalse(workspace.hasSavedEdit)
        XCTAssertEqual(workspace.receipts.count, 2)
        XCTAssertEqual(workspace.selected?.revisions.count, saved.revisions.count + 1)
        workspace.suspend()
    }

    func testEditCheckpointUsesEncryptedStorageAndSurvivesFailedRevision() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let record = try await create(store)
        var draft = ReceiptReviewDraft(fields: record.current.fields)
        draft.lines[0].name = "FICTIONAL PRIVATE EDIT MARKER"
        let edit = ReceiptEditCheckpoint(id: UUID(), baseRevision: record.current.id, draft: draft, target: .line(draft.lines[0].id))
        try await store.writeSavedEdit(edit, for: record.id)
        try await store.close()
        let raw = try Data(contentsOf: url.appendingPathComponent("receipts.sqlite"))
        XCTAssertNil(raw.range(of: Data(draft.lines[0].name.utf8)))
        let faulty = try ReceiptStore(directory: url, keyProvider: Key(), fault: { point in
            if point == .beforeCommit { throw ReceiptStoreError.injectedFailure }
        })
        do {
            _ = try await faulty.revise(id: record.id, expectedRevision: record.current.id, fields: draft.fields,
                                        review: .sourceReviewed, resolvingEdit: edit.id)
            XCTFail("The injected failure must roll back the revision and edit cleanup")
        } catch { XCTAssertEqual(error as? ReceiptStoreError, .injectedFailure) }
        let current = try await faulty.receipt(id: record.id)
        let checkpoint = try await faulty.savedEdit(for: record.id)
        XCTAssertEqual(current, record)
        XCTAssertEqual(checkpoint, edit)
        try await faulty.close()
    }

    func testStaleEditRequiresExplicitDiscardAndReceiptDeletionRemovesItsCheckpoint() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let record = try await create(store)
        let draft = ReceiptReviewDraft(fields: record.current.fields)
        let edit = ReceiptEditCheckpoint(id: UUID(), baseRevision: record.current.id, draft: draft, target: nil)
        try await store.writeSavedEdit(edit, for: record.id)
        let revision = try await store.revise(id: record.id, expectedRevision: record.current.id,
                                              fields: record.current.fields, review: .sourceReviewed)
        do {
            try await store.writeSavedEdit(edit, for: record.id)
            XCTFail("An editor based on an older revision must use conflict recovery")
        } catch { XCTAssertEqual(error as? ReceiptStoreError, .editConflict) }
        let stale = try await store.savedEdit(for: record.id)
        XCTAssertEqual(stale, edit)
        try await store.discardSavedEdit(for: record.id, matching: edit.id)
        let discarded = try await store.savedEdit(for: record.id)
        XCTAssertNil(discarded)
        let retried = ReceiptEditCheckpoint(id: UUID(), baseRevision: revision.current.id, draft: draft, target: nil)
        try await store.writeSavedEdit(retried, for: record.id)
        try await store.delete(id: record.id)
        let removed = try await store.savedEdit(for: record.id)
        XCTAssertNil(removed)
        try await store.close()
    }

    func testInvalidEncryptedPlanStructureFailsClosed() async throws {
        let url = directory(); defer { try? FileManager.default.removeItem(at: url) }
        let store = try ReceiptStore(directory: url, keyProvider: Key())
        let record = try await create(store); try await store.close()
        var invalid = record; var plan = SplitFixture.plan(record); plan.participants.append(plan.participants[0]); invalid.splitPlan = plan
        let cipher = try ReceiptStoreCipher(key: Data(repeating: 0x56, count: 32))
        let db = try ReceiptSQLiteDatabase(url: url.appendingPathComponent("receipts.sqlite"), create: false)
        let payload = try cipher.seal(JSONEncoder().encode(invalid), context: ReceiptStoreCipher.receiptContext(record.id))
        try db.run("UPDATE receipts SET payload = ? WHERE id = ?", [.blob(payload), .text(record.id.uuidString)]); try db.close()
        let reopened = try ReceiptStore(directory: url, keyProvider: Key())
        do { _ = try await reopened.receipt(id: record.id); XCTFail("Invalid plan loaded") } catch { XCTAssertEqual(error as? SplitError, .invalidPlan) }
        try await reopened.close()
    }
}
