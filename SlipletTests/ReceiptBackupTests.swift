import XCTest
import CryptoKit
@testable import Sliplet

/// Fictional records/images and fresh per-test stores only; never uses application storage/Keychain.
@MainActor final class ReceiptBackupTests: XCTestCase {
    private let password = "fictional-backup-password-2026"
    private var roots: [URL] = []
    override func tearDown() async throws { await MainActor.run { for root in roots { try? FileManager.default.removeItem(at: root) }; roots = [] } }
    private func directory() throws -> URL {
        let url = try ReceiptBackupArchive.temporaryDirectory(); roots.append(url); return url
    }
    private func store(key: UInt8 = 0x41, fault: (@Sendable (ReceiptStore.FaultPoint) throws -> Void)? = nil) throws -> ReceiptStore {
        try ReceiptStore(directory: directory(), keyProvider: ReceiptBackupTemporaryKey(bytes: Data(repeating: key, count: 32)), fault: fault)
    }
    private func record(_ store: ReceiptStore, finalized: Bool = false) async throws -> ReceiptRecord {
        let fixture = SplitFixture.record(amounts: [101, 200], adjustments: [(.tax, 3)])
        var draft = ReceiptReviewDraft(fields: fixture.current.fields)
        draft.subtotalNotPrinted = draft.subtotal.isEmpty
        draft.sourceOpened = true; draft.sourceChecked = finalized
        draft.guidanceChecks = ["fixture-check": "fixture-signature"]
        let created = try await store.create(extraction: fixture.original, originalImage: SyntheticFixture.imageData(), mediaType: "image/png",
            correction: draft.fields, review: finalized ? .sourceReviewed : .draft, reviewInput: JSONEncoder().encode(draft))
        if !finalized { return created }
        var plan = SplitFixture.plan(created, owners: [[SplitFixture.a], [SplitFixture.b, SplitFixture.c]])
        plan.materializeAppearance()
        plan.participants[1].color = .violet
        return try await store.saveSplit(id: created.id, expectedRevision: created.current.id, expectedPlan: nil, plan: plan, finalize: true)
    }
    private func backup(_ source: ReceiptStore) async throws -> URL {
        let url = try directory().appendingPathComponent("fixture.slipletbackup")
        try await source.exportBackup(to: url, password: password, permit: ReceiptOperationPermit())
        return url
    }
    private func prepare(_ url: URL, password override: String? = nil) async throws -> ReceiptPreparedBackup {
        try await ReceiptBackupPreparation.prepare(url: url, password: override ?? password, permit: ReceiptOperationPermit())
    }
    private func customArchive(records: [(ReceiptRecord, Data)], count: Int? = nil, schema: Int64 = 2,
                               version: Int = 1, shoppingCount: Int? = nil, shoppingBytes: Data? = nil,
                               walletCount: Int? = nil, wallets: [ReceiptWalletCollection]? = nil,
                               returns: [ReceiptBackupReturn]? = nil) throws -> URL {
        let url = try directory().appendingPathComponent("custom.slipletbackup"), lease = ReceiptOperationPermit()
        let writer = try ReceiptBackupArchive.Writer(url: url, password: password)
        try writer.write(JSONEncoder().encode(ReceiptBackupManifest(version: version, storeSchema: schema, createdAt: Date(),
            receiptCount: count ?? records.count, walletSettings: ReceiptWalletSettings(),
            shoppingItemCount: shoppingCount, customWalletCount: walletCount, returnCount: returns?.count)), maximum: 16_384, permit: lease)
        for (record, data) in records {
            try writer.write(JSONEncoder().encode(record), maximum: ReceiptStore.maximumRecordBytes, permit: lease)
            try writer.write(data, maximum: ReceiptStore.maximumAssetBytes, permit: lease)
        }
        if let shoppingBytes {
            try writer.write(shoppingBytes, maximum: ReceiptStore.maximumRecordBytes, permit: lease)
        }
        if let wallets {
            try writer.write(JSONEncoder().encode(wallets), maximum: ReceiptStore.maximumRecordBytes, permit: lease)
        }
        if let returns {
            try writer.write(JSONEncoder().encode(returns), maximum: ReceiptStore.maximumRecordBytes, permit: lease)
        }
        try writer.finish(); return url
    }
    private func fails(_ url: URL, expected: ReceiptBackupError? = nil, password override: String? = nil) async {
        do { _ = try await prepare(url, password: override); XCTFail("Invalid archive accepted") }
        catch { if let expected { XCTAssertEqual(error as? ReceiptBackupError, expected) } }
    }
    func testGroupBackupIndependentPartialAndLegacyRestore() async throws {
        let source = try store(), fresh = try store(key: 2), partial = try store(key: 3)
        var records = [ReceiptRecord](), images = [Data]()
        for index in 0..<3 {
            let (image, extraction, draft) = SyntheticSearchPreview.fixture(index, organized: true)
            images.append(image)
            records.append(try await source.create(extraction: extraction, originalImage: image,
                mediaType: "image/png", correction: draft.fields, review: .sourceReviewed))
        }
        func restore(_ url: URL, into target: ReceiptStore) async throws {
            let staged = try await prepare(url)
            let preview = try await target.previewBackup(staged, permit: ReceiptOperationPermit())
            _ = try await target.mergeBackup(staged, expected: preview, permit: ReceiptOperationPermit())
        }
        let first = records[0], second = records[1]
        let rows = records.map { PurchaseEvidence(record: $0, lineID: $0.current.fields.items[0].id) }
        let group = PurchaseGroupChoice(id: UUID(), members: rows, verdict: .sameProduct)
        let excluded = PurchaseGroupChoice(id: UUID(), members: records.prefix(2).map {
            PurchaseEvidence(record: $0, lineID: $0.current.fields.items[1].id)
        }, verdict: .differentProduct)
        let change = PurchaseGroupChange(choices: [group, excluded],
            records: Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) }))
        let saved = try await source.applyPurchaseGroups(change)
        let archive = try await backup(source)
        try await restore(archive, into: fresh)
        let copies = try await fresh.receipts()
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: copies.map { ($0.id, $0) }), saved)
        let one = try XCTUnwrap(saved[first.id])
        try await restore(customArchive(records: [(one, images[0])]), into: partial)
        let isolated = try await partial.receipts()
        XCTAssertTrue(PurchaseHistoryEntry.entries(for: rows[0].endpoint, in: isolated).isEmpty)
        var legacy = second
        legacy.purchaseLinks = PurchaseLinks(version: 1)
        try await restore(customArchive(records: [(legacy, images[1])]), into: partial)
        var fields = second.current.fields
        fields.items[0].description = "Fictional corrected variant"
        let edited = try await partial.revise(id: second.id, expectedRevision: second.current.id, fields: fields)
        try await restore(archive, into: partial)
        let mixed = try await partial.receipts()
        XCTAssertEqual(mixed.first { $0.id == second.id }, edited)
        let entries = PurchaseHistoryEntry.entries(for: rows[0].endpoint, in: mixed)
        XCTAssertEqual(entries.map(\.id), [rows[2].endpoint])
        let undone = try await source.applyPurchaseGroups(XCTUnwrap(change.undo(after: saved)))
        let cleared = try store(key: 4)
        try await restore(backup(source), into: cleared)
        try await restore(archive, into: cleared)
        let afterReplay = try await cleared.receipts()
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: afterReplay.map { ($0.id, $0) }), undone)
        XCTAssertEqual(undone[first.id]?.purchaseLinks?.retired, [group.id, excluded.id])
    }

    func testCrossKeyRoundTripPreservesOriginalRevisionsGuidanceOrganizationAndExactSplit() async throws {
        let source = try store(), destination = try store(key: 0x72)
        let destinationDirectory = await destination.directory
        let saved = try await record(source, finalized: true)
        _ = try await source.organize(id: saved.id, expectedRevision: saved.current.id, action: .archive)
        let expected = try await source.organize(id: saved.id, expectedRevision: saved.current.id, action: .star)
        let settings = ReceiptWalletSettings(leftSwipe: .delete, rightSwipe: .none,
                                             paperAppearance: .charcoal, walletColor: .black)
        try await source.saveWalletSettings(settings)
        let url = try await backup(source), prepared = try await prepare(url)
        let independent = FileManager.default.temporaryDirectory.appendingPathComponent("P205-independent-fictional.slipletbackup")
        try? FileManager.default.removeItem(at: independent)
        try FileManager.default.copyItem(at: url, to: independent)
        let evidence: [String: String] = ["testOnlyPassword": password, "receiptID": expected.id.uuidString,
            "imageSHA256": expected.asset.sha256.map { String(format: "%02x", $0) }.joined(),
            "reviewInputSHA256": Data(SHA256.hash(data: expected.current.reviewInput!)).map { String(format: "%02x", $0) }.joined(), "revisionCount": String(expected.revisions.count), "splitTotalCents": "304"]
        try JSONSerialization.data(withJSONObject: evidence, options: [.sortedKeys]).write(to: independent.deletingPathExtension().appendingPathExtension("json"))
        XCTAssertEqual(prepared.manifest.walletSettings, settings)
        let preview = try await destination.previewBackup(prepared, permit: ReceiptOperationPermit())
        XCTAssertEqual(preview, .init(total: 1, added: 1, skipped: 0, conflicts: 0))
        _ = try await destination.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit())
        let loaded = try await destination.receipt(id: expected.id), original = try await destination.originalImage(receiptID: expected.id)
        XCTAssertEqual(loaded, expected); XCTAssertEqual(original, try SyntheticFixture.imageData())
        XCTAssertEqual(try ReceiptSplitEngine.compute(XCTUnwrap(loaded), plan: XCTUnwrap(loaded?.splitPlan)).total, 304)
        let localSettings = try await destination.walletSettings(); XCTAssertEqual(localSettings, ReceiptWalletSettings())
        let archive = try Data(contentsOf: url), database = try Data(contentsOf: destinationDirectory.appendingPathComponent("receipts.sqlite"))
        for text in ["Fictional", "participants", "rawOCR", "guidanceChecks", "sourceReviewed", password] {
            XCTAssertNil(archive.range(of: Data(text.utf8))); XCTAssertNil(database.range(of: Data(text.utf8)))
        }
        try await source.close(); try await destination.close()
        let reopened = try ReceiptStore(directory: destinationDirectory, keyProvider: ReceiptBackupTemporaryKey(bytes: Data(repeating: 0x72, count: 32)))
        let again = try await reopened.receipt(id: expected.id); XCTAssertEqual(again, expected); try await reopened.close()
    }
    #if DEBUG || SLIPLET_EVALUATION
    func testEvaluationOnlyContainsCurrentLabelsAndOriginals() async throws {
        let source = try store()
        let finished = try await record(source, finalized: true)
        let draft = try await record(source)
        let url = try directory().appendingPathComponent("sample.slipleteval")
        let permit = ReceiptOperationPermit()
        try await source.exportEvaluation(to: url, password: password, permit: permit)
        let reader = try ReceiptBackupArchive.Reader(url: url, password: password)
        let manifest = try JSONDecoder().decode(ReceiptStore.EvaluationManifest.self,
            from: reader.read(maximum: 1024, permit: permit))
        XCTAssertEqual(manifest.count, 2)
        var expected = [finished, draft]
        for _ in 0..<manifest.count {
            let data = try reader.read(maximum: ReceiptStore.maximumRecordBytes, permit: permit)
            let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(Set(keys.keys), ["review", "checked", "fields", "sha256"])
            let label = try JSONDecoder().decode(ReceiptStore.EvaluationLabel.self, from: data)
            let index = try XCTUnwrap(expected.firstIndex { $0.current.review == label.review })
            let original = expected.remove(at: index)
            XCTAssertEqual(label.fields, original.current.fields)
            XCTAssertEqual(label.sha256, original.asset.sha256)
            let bytes = try await source.originalImage(receiptID: original.id)
            XCTAssertEqual(try reader.read(maximum: ReceiptStore.maximumAssetBytes, permit: permit), bytes)
        }
        try reader.finish()
        await fails(url)
        try await source.close()
    }
    #endif

    func testLongSourceCheckSignatureSurvivesBackup() async throws {
        let source = try store(), target = try store(key: 0x71)
        let fixture = SplitFixture.record(amounts: Array(repeating: 123, count: 12))
        var draft = ReceiptReviewDraft(fields: fixture.current.fields)
        draft.subtotalNotPrinted = draft.subtotal.isEmpty
        let check = ReceiptReviewGuidance(id: "source", title: "", message: "", target: .source,
                                          sourceLineIDs: [], requiresCorrection: false)
        let signature = check.signature(in: draft)
        XCTAssertGreaterThan(signature.utf8.count, 1_024)
        draft.guidanceChecks = [check.id: signature]
        let record = try await source.create(extraction: fixture.original, originalImage: SyntheticFixture.imageData(),
            mediaType: "image/png", correction: draft.fields, review: .finished, reviewInput: JSONEncoder().encode(draft))
        let prepared = try await prepare(backup(source))
        let preview = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        _ = try await target.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit())
        let restored = try await target.receipt(id: record.id)
        XCTAssertEqual(restored, record)
        try await source.close()
        try await target.close()
    }

    func testFinishedWithoutSourceConfirmationSurvivesBackupAndRemainsSplittable() async throws {
        let source = try store(), target = try store(key: 0x71)
        let fixture = SplitFixture.record(amounts: [125, 275])
        var draft = ReceiptReviewDraft(fields: fixture.current.fields)
        draft.subtotalNotPrinted = draft.subtotal.isEmpty
        let bytes = try SyntheticFixture.imageData()
        let record = try await source.create(extraction: fixture.original, originalImage: bytes, mediaType: "image/png",
            correction: draft.fields, review: .finished, reviewInput: JSONEncoder().encode(draft))
        let prepared = try await prepare(backup(source))
        let preview = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        _ = try await target.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit())
        let fetched = try await target.receipt(id: record.id)
        let restored = try XCTUnwrap(fetched)
        XCTAssertEqual(restored, record)
        XCTAssertTrue(ReceiptCompletion.isComplete(restored))
        let plan = SplitFixture.plan(restored)
        XCTAssertEqual(try ReceiptSplitEngine.compute(restored, plan: plan).total, 400)
    }

    func testItemCareRestoreAndDeadlineRules() async throws {
        let source = try store(), target = try store(key: 0x65)
        let permit = ReceiptOperationPermit()
        let purchase = try await record(source)
        let id = purchase.current.fields.items[0].id
        let day = try ReceiptDate(year: 2030, month: 8, day: 19)
        let earlier = try ReceiptDate(year: 2030, month: 1, day: 1)
        let warranty = ReceiptReturnReminder(token: UUID(), returnBy: day, notifyAt: Date.distantFuture, isWarranty: true)
        var value = ReceiptItemCare(lineID: id, status: .partial, warranty: warranty,
                                    returns: .init(token: UUID(), returnBy: earlier, notifyAt: nil), note: "FICTIONAL NOTE")
        let updated = try await source.setItemCare(receipt: purchase, value: value)
        XCTAssertEqual(updated.revisions, purchase.revisions)
        XCTAssertEqual(ReceiptItemDeadline.upcoming([updated], today: earlier).map { $0.reminder.returnBy }, [earlier, day])
        XCTAssertEqual(ReceiptItemDeadline.upcoming([updated], today: day).count, 1)
        do {
            _ = try await source.setItemCare(receipt: purchase, value: value)
            XCTFail("Stale edit accepted")
        } catch ReceiptStoreError.editConflict {}
        let url = try await backup(source)
        XCTAssertNil(try Data(contentsOf: url).range(of: Data("FICTIONAL NOTE".utf8)))
        let staged = try await prepare(url)
        let preview = try await target.previewBackup(staged, permit: permit)
        _ = try await target.mergeBackup(staged, expected: preview, permit: permit)
        let restored = try await target.receipt(id: purchase.id)
        value.warranty?.notifyAt = nil
        XCTAssertEqual(restored?.care(for: id), value)
        let trash = try await source.moveToTrash(updated, permit: permit)
        try await source.changeTrash(trash, action: .restore, permit: permit)
        let recovered = try await source.receipt(id: purchase.id)
        XCTAssertEqual(recovered?.care(for: id), value)
        value.status = .returned
        let completed = try await source.setItemCare(receipt: XCTUnwrap(recovered), value: value)
        XCTAssertTrue(completed.itemReminders.isEmpty)
        XCTAssertTrue(ReceiptItemDeadline.upcoming([completed], today: earlier).isEmpty)
        let cleared = try await source.setItemCare(receipt: completed, value: .init(lineID: id))
        XCTAssertEqual(cleared, purchase)
    }

    func testRefundLinksRemainExactThroughEditsAndEncryptedRestore() async throws {
        let source = try store(), target = try store(key: 0x7A)
        let permit = ReceiptOperationPermit()
        func receipt(amount: Int64, image: Data, review: ReceiptRevision.Review = .sourceReviewed) async throws -> ReceiptRecord {
            let fixture = SplitFixture.record(amounts: [amount])
            return try await source.create(extraction: fixture.original, originalImage: image, mediaType: "image/png",
                                           correction: fixture.current.fields, review: review)
        }

        let purchase = try await receipt(amount: 1_234, image: SyntheticFixture.imageData())
        let imageURL = try XCTUnwrap(Bundle.main.url(forResource: "sample-receipt", withExtension: "png"))
        let refund = try await receipt(amount: -450, image: Data(contentsOf: imageURL))
        let reusedImage = try await receipt(amount: -450, image: Data(contentsOf: imageURL))
        let duplicatePurchase = try await receipt(amount: 2_000, image: SyntheticFixture.imageData())
        let pending = try await receipt(amount: -175, image: Data(contentsOf: imageURL), review: .draft)
        do {
            _ = try await source.saveRefundLink(refund: pending, change: .link(to: purchase), permit: permit)
            XCTFail("A draft must not become refund evidence")
        } catch ReceiptRefundLinkError.incompatible {}

        let linked = try await source.saveRefundLink(refund: refund, change: .link(to: purchase), permit: permit)
        XCTAssertEqual(linked.refundLink, .init(purchase: purchase))
        XCTAssertEqual(linked.revisions, refund.revisions)
        let line = purchase.current.fields.items[0].id
        let item = ReceiptItemCare(lineID: line, status: .partial, refundID: linked.id, refundAssetID: linked.asset.id)
        let attached = try await source.setItemCare(receipt: purchase, value: item)
        XCTAssertTrue(attached.care(for: line)?.matches(linked) == true)
        XCTAssertFalse(item.matches(reusedImage))
        let trashedRefund = try await source.moveToTrash(linked, permit: permit)
        try await source.changeTrash(trashedRefund, action: .restore, permit: permit)
        let undone = try await source.receipt(id: purchase.id)
        XCTAssertEqual(undone?.care(for: line), item)
        let detached = try await source.saveRefundLink(refund: linked, change: .unlink, permit: permit)
        let owner = try await source.receipt(id: purchase.id)
        XCTAssertEqual(owner?.care(for: line)?.status, .partial)
        XCTAssertNil(owner?.care(for: line)?.refundID)
        XCTAssertNil(owner?.care(for: line)?.refundAssetID)
        _ = try await source.saveRefundLink(refund: detached, change: .link(to: purchase), permit: permit)
        _ = try await source.setItemCare(receipt: XCTUnwrap(owner), value: .init(lineID: line))
        let deleted = try await source.moveToTrash(purchase, permit: permit)
        try await source.changeTrash(deleted, action: .restore, permit: permit)
        let recoveredPurchase = try await source.receipt(id: purchase.id)
        let restoredRefund = try await source.receipt(id: linked.id)
        XCTAssertEqual(recoveredPurchase, purchase)
        XCTAssertEqual(restoredRefund, linked)
        XCTAssertEqual(ReceiptRefundLink.totalRefunded([linked], for: purchase)?.minorUnits, 450)
        do {
            _ = try await source.saveRefundLink(refund: linked, change: .link(to: duplicatePurchase), permit: permit)
            XCTFail("A refund can have only one original purchase")
        } catch ReceiptRefundLinkError.alreadyLinked {}
        let duplicate = try await source.saveRefundLink(refund: reusedImage, change: .link(to: purchase), permit: permit)
        XCTAssertNil(ReceiptRefundLink.totalRefunded([linked, duplicate], for: purchase), "A duplicate image must not inflate the sum.")
        _ = try await source.saveRefundLink(refund: duplicate, change: .unlink, permit: permit)

        var fields = linked.current.fields
        fields.items[0].description = "FICTIONAL EDITED REFUND"
        let revised = try await source.revise(id: linked.id, expectedRevision: linked.current.id, fields: fields, review: .sourceReviewed)
        XCTAssertEqual(revised.refundLink, linked.refundLink)

        let prepared = try await prepare(backup(source))
        let preview = try await target.previewBackup(prepared, permit: permit)
        _ = try await target.mergeBackup(prepared, expected: preview, permit: permit)
        let restoredReceipt = try await target.receipt(id: refund.id)
        let restoredPurchase = try await target.receipt(id: purchase.id)
        let restored = try XCTUnwrap(restoredReceipt)
        XCTAssertEqual(restored, revised)
        XCTAssertEqual(ReceiptRefundLink.totalRefunded([restored], for: try XCTUnwrap(restoredPurchase))?.minorUnits, 450)
        try await target.delete(id: purchase.id, permit: permit)
        let orphaned = try await target.receipt(id: refund.id)
        let unlinked = try await target.saveRefundLink(refund: try XCTUnwrap(orphaned), change: .unlink, permit: permit)
        XCTAssertNil(unlinked.refundLink)
        XCTAssertEqual(unlinked.asset, restored.asset)
        try await source.close(); try await target.close()
    }

    func testConfirmedPositiveRefundKeepsPrintedTotalThroughRestoreAndUnlink() async throws {
        let source = try store(), target = try store(key: 0x7B)
        let permit = ReceiptOperationPermit()
        let purchase = try await record(source, finalized: true)
        let sample = try XCTUnwrap(Bundle.main.url(forResource: "sample-receipt", withExtension: "png"))
        let fixture = SplitFixture.record(amounts: [125])
        let candidate = try await source.create(extraction: fixture.original, originalImage: Data(contentsOf: sample),
            mediaType: "image/png", correction: fixture.current.fields, review: .sourceReviewed)
        do {
            _ = try await source.saveRefundLink(refund: candidate, change: .link(to: purchase), permit: permit)
            XCTFail("A positive total requires express confirmation")
        } catch ReceiptRefundLinkError.incompatible {}

        let linked = try await source.saveRefundLink(refund: candidate,
            change: .link(to: purchase, confirmPositive: true), permit: permit)
        XCTAssertEqual(linked.current.fields.total?.minorUnits, 125)
        XCTAssertEqual(linked.revisions, candidate.revisions)
        XCTAssertEqual(linked.purchaseOverviewTotal?.minorUnits, -125)
        XCTAssertEqual(ReceiptRefundLink.totalRefunded([linked], for: purchase)?.minorUnits, 125)

        let prepared = try await prepare(backup(source))
        let preview = try await target.previewBackup(prepared, permit: permit)
        _ = try await target.mergeBackup(prepared, expected: preview, permit: permit)
        let restored = try await target.receipt(id: candidate.id)
        XCTAssertEqual(restored, linked)
        let unlinked = try await target.saveRefundLink(refund: try XCTUnwrap(restored), change: .unlink, permit: permit)
        XCTAssertNil(unlinked.refundLink)
        XCTAssertEqual(unlinked.purchaseOverviewTotal?.minorUnits, -125)
        let reverted = try await target.saveRefundLink(refund: unlinked, change: .treatAsPurchase, permit: permit)
        XCTAssertEqual(reverted.purchaseOverviewTotal?.minorUnits, 125)
        XCTAssertEqual(reverted.revisions, linked.revisions)
        try await source.close(); try await target.close()
    }

    func testShoppingBackupAcrossDifferentKeysPreservesExactSourceAndLocalEdits() async throws {
        let source = try store(), target = try store(key: 0x73)
        let receipt = try await record(source, finalized: true)
        let line = try XCTUnwrap(receipt.current.fields.items.first)
        let link = PurchaseEndpoint(receiptID: receipt.id, lineID: line.id)
        let linked = try await source.addShoppingPurchase(link)
        let manual = ShoppingList.Item(name: "FICTIONAL PRIVATE FRESH APPLES", quantity: 3, checked: true)
        let expected = try await source.changeShoppingList(.insert(manual, at: 0))
        let url = try await backup(source)
        XCTAssertNil(try Data(contentsOf: url).range(of: Data(manual.name.utf8)))
        let prepared = try await prepare(url)
        XCTAssertEqual(prepared.manifest.version, 2)
        XCTAssertEqual(prepared.manifest.shoppingItemCount, 2)

        let preview = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        XCTAssertEqual(preview.added, 1)
        XCTAssertEqual(preview.shopping?.missingIDs, [manual.id, linked.itemID])
        _ = try await target.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit())
        let restored = try await target.shoppingList()
        XCTAssertEqual(restored, expected)
        let resolved = try await target.receipt(id: link.receiptID)
        XCTAssertEqual(resolved?.current.fields.items.first { $0.id == link.lineID }, line)
        let original = try await target.originalImage(receiptID: link.receiptID)
        XCTAssertEqual(original, try SyntheticFixture.imageData())
        let database = await target.directory.appendingPathComponent("receipts.sqlite")
        XCTAssertNil(try Data(contentsOf: database).range(of: Data(manual.name.utf8)))

        _ = try await target.changeShoppingList(.remove(id: linked.itemID))
        let localLink = ShoppingList.Item(name: "FICTIONAL LOCAL PURCHASE NAME", quantity: 4, checked: true, purchase: link)
        _ = try await target.changeShoppingList(.insert(localLink, at: 0))
        let local = try await target.changeShoppingList(.edit(id: manual.id, name: "FICTIONAL LOCAL APPLES", quantity: 5))
        let repeatPreview = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        XCTAssertFalse(repeatPreview.hasAdditions)
        XCTAssertEqual(repeatPreview.shopping?.skipped, 2)
        _ = try await target.mergeBackup(prepared, expected: repeatPreview, permit: ReceiptOperationPermit())
        let afterRepeat = try await target.shoppingList()
        XCTAssertEqual(afterRepeat, local)
        try await source.close()
        try await target.close()
    }

    func testLegacyBackupLeavesShoppingListAndShoppingOnlyBackupCanBeRestored() async throws {
        let source = try store(), target = try store(key: 0x78)
        let initial = ShoppingList.Item(name: "FICTIONAL LOCAL MILK")
        _ = try await target.changeShoppingList(.insert(initial, at: 0))
        let targetWallets = try await target.changeWalletCollections(
            .create(id: UUID(), title: "Local Wallet", color: .black, receipts: []))
        let legacy = try await prepare(customArchive(records: []))
        XCTAssertEqual(legacy.manifest.version, 1)
        let legacyPreview = try await target.previewBackup(legacy, permit: ReceiptOperationPermit())
        XCTAssertNil(legacyPreview.shopping)
        XCTAssertNil(legacyPreview.wallets)
        _ = try await target.mergeBackup(legacy, expected: legacyPreview, permit: ReceiptOperationPermit())
        let afterLegacy = try await target.shoppingList()
        XCTAssertEqual(afterLegacy.items, [initial])

        let incoming = ShoppingList.Item(name: initial.name, quantity: 2)
        _ = try await source.changeShoppingList(.insert(incoming, at: 0))
        let shoppingOnly = try await prepare(backup(source))
        XCTAssertEqual(shoppingOnly.manifest.version, 2)
        let preview = try await target.previewBackup(shoppingOnly, permit: ReceiptOperationPermit())
        XCTAssertEqual(preview.total, 0)
        XCTAssertTrue(preview.hasAdditions)
        XCTAssertEqual(preview.shopping?.added, 1)
        _ = try await target.mergeBackup(shoppingOnly, expected: preview, permit: ReceiptOperationPermit())
        let restored = try await target.shoppingList()
        XCTAssertEqual(restored.items, [initial, incoming])
        let keptWallets = try await target.walletCollections()
        XCTAssertEqual(keptWallets, targetWallets)
        try await source.close()
        try await target.close()
    }

    func testShoppingRestoreRejectsWrongCountsAndChangedPreview() async throws {
        let source = try store(), target = try store(key: 0x76)
        let first = ShoppingList.Item(name: "FICTIONAL FIRST SHOPPING ITEM")
        let second = ShoppingList.Item(name: "FICTIONAL SECOND SHOPPING ITEM")
        _ = try await source.changeShoppingList(.insert(first, at: 0))
        let list = try await source.changeShoppingList(.insert(second, at: 0))
        let bytes = try JSONEncoder().encode(list)
        await fails(try customArchive(records: [], version: 2, shoppingCount: 1, shoppingBytes: bytes), expected: .invalidArchive)
        await fails(try customArchive(records: [], version: 2, shoppingCount: 2), expected: .invalidArchive)

        let repeated = try JSONEncoder().encode(["items": [first, first]])
        await fails(try customArchive(records: [], version: 2, shoppingCount: 2, shoppingBytes: repeated),
                    expected: .invalidArchive)
        let prepared = try await prepare(backup(source))
        _ = try await target.changeShoppingList(.insert(first, at: 0))
        let expected = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        XCTAssertEqual(expected.shopping?.missingIDs, [second.id])
        _ = try await target.changeShoppingList(.remove(id: first.id))
        let changed = try await target.changeShoppingList(.insert(second, at: 0))
        do {
            _ = try await target.mergeBackup(prepared, expected: expected, permit: ReceiptOperationPermit())
            XCTFail("The same count with different items must require a new preview")
        } catch { XCTAssertEqual(error as? ReceiptBackupError, .changedPreview) }
        let kept = try await target.shoppingList()
        XCTAssertEqual(kept, changed)
        try await source.close()
        try await target.close()
    }

    func testFailedCommitRollsBackReceiptsAndShoppingTogether() async throws {
        let source = try store()
        let receipt = try await record(source)
        let line = try XCTUnwrap(receipt.current.fields.items.first)
        _ = try await source.addShoppingPurchase(.init(receiptID: receipt.id, lineID: line.id))
        _ = try await source.changeWalletCollections(
            .create(id: UUID(), title: "Fictional Wallet", color: .ivory, receipts: [receipt.id]))
        let prepared = try await prepare(backup(source))
        let target = try store(key: 0x79) { if $0 == .beforeCommit { throw ReceiptStoreError.injectedFailure } }
        let preview = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        XCTAssertEqual(preview.added, 1)
        XCTAssertEqual(preview.shopping?.added, 1)
        XCTAssertEqual(preview.wallets?.added, 1)
        do {
            _ = try await target.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit())
            XCTFail("Injected failure should roll the entire import back")
        } catch { XCTAssertEqual(error as? ReceiptStoreError, .injectedFailure) }
        let receipts = try await target.receipts()
        let list = try await target.shoppingList()
        let wallets = try await target.walletCollections()
        XCTAssertTrue(receipts.isEmpty)
        XCTAssertTrue(list.items.isEmpty)
        XCTAssertTrue(wallets.isEmpty)
        try await source.close()
        try await target.close()
    }

    func testReturnBackupRestoresDatesWithoutNotificationsAndPreservesLocalDecisions() async throws {
        let source = try store(), target = try store(key: 0x72)
        let first = try await record(source), second = try await record(source)
        let deadline = try ReceiptDate(year: 2031, month: 2, day: 3)
        let active = ReceiptReturnReminder(token: UUID(), returnBy: deadline, notifyAt: .now.addingTimeInterval(3600))
        let handled = ReceiptReturnReminder(token: UUID(), returnBy: deadline, notifyAt: nil, handledAt: .now)
        try await source.setReturnReminder(active, for: first.id)
        try await source.setReturnReminder(handled, for: second.id)
        let prepared = try await prepare(backup(source))
        XCTAssertEqual(prepared.manifest.version, 4)
        let permit = ReceiptOperationPermit()
        let preview = try await target.previewBackup(prepared, permit: permit)
        XCTAssertEqual(preview.returns.count, 2)
        _ = try await target.mergeBackup(prepared, expected: preview, permit: permit)
        let restored = try await target.returnReminders()
        XCTAssertEqual(restored[first.id]?.returnBy, deadline)
        XCTAssertNotEqual(restored[first.id]?.token, active.token)
        XCTAssertNil(restored[first.id]?.notifyAt)
        XCTAssertEqual(restored[second.id]?.handledAt, handled.handledAt)
        try await target.setReturnReminder(nil, for: first.id)
        try await target.setReturnReminder(active, for: second.id)
        let repeatPreview = try await target.previewBackup(prepared, permit: permit)
        XCTAssertTrue(repeatPreview.returns.isEmpty)
        _ = try await target.mergeBackup(prepared, expected: repeatPreview, permit: permit)
        let kept = try await target.returnReminders()
        XCTAssertEqual(kept, [second.id: active])
        try await source.close()
        try await target.close()
    }

    func testReturnBackupRejectsDuplicateAndUnrelatedReferences() async throws {
        let source = try store()
        let first = try await record(source), second = try await record(source)
        let image = try SyntheticFixture.imageData()
        let records = [(first, image), (second, image)]
        let deadline = try ReceiptDate(year: 2031, month: 2, day: 3)
        let entry = ReceiptBackupReturn(receiptID: first.id, returnBy: deadline, handledAt: nil)
        let unknown = ReceiptBackupReturn(receiptID: UUID(), returnBy: deadline, handledAt: nil)
        for entries in [[entry, entry], [unknown]] {
            let url = try customArchive(records: records, version: 4, returns: entries)
            await fails(url, expected: .invalidArchive)
        }
        try await source.close()
    }

    func testCustomWalletRuleAndManualExceptionsRestoreAcrossKeys() async throws {
        let source = try store(), target = try store(key: 0x73)
        let included = try await record(source)
        let excluded = try await record(source)
        let merchant = try XCTUnwrap(excluded.current.fields.merchant)
        let importedWalletID = UUID(), existingWalletID = UUID()
        let legacy = try await prepare(backup(source))
        let initial = try await target.previewBackup(legacy, permit: ReceiptOperationPermit())
        _ = try await target.mergeBackup(legacy, expected: initial, permit: ReceiptOperationPermit())
        // Both receipts exist locally. The special assignments must still use their IDs after an edit.
        var fields = included.current.fields
        fields.merchant = "FICTIONAL OTHER STORE"
        _ = try await target.revise(id: included.id, expectedRevision: included.current.id, fields: fields)
        let newLocalReceipt = try await record(target)

        let rule = ReceiptWalletRule(merchants: [.value(merchant)])
        _ = try await source.changeWalletCollections(.create(id: importedWalletID, title: "Grocery", color: .ivory,
                                                               receipts: [included.id], rule: rule))
        _ = try await source.changeWalletCollections(.assign(receipts: [excluded.id], changes: [importedWalletID: false]))
        _ = try await source.changeWalletCollections(.create(id: existingWalletID, title: "Travel", color: .black, receipts: []))
        let sourceWallets = try await source.changeWalletCollections(.create(id: UUID(), title: "Household", color: .black, receipts: []))

        _ = try await target.changeWalletCollections(.create(id: existingWalletID, title: "Local Travel", color: .brown, receipts: []))
        let previous = try await target.changeWalletCollections(.create(id: UUID(), title: "Hóusehold", color: .brown, receipts: []))
        let prepared = try await prepare(backup(source))
        XCTAssertEqual(prepared.manifest.version, 3)
        XCTAssertNil(prepared.manifest.shoppingItemCount)
        let preview = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        XCTAssertEqual(preview.added, 0)
        XCTAssertTrue(preview.hasAdditions)
        XCTAssertEqual(preview.wallets?.added, 1)
        XCTAssertEqual(preview.wallets?.skipped, 2)
        XCTAssertEqual(preview.wallets?.skippedAssignments, 0)
        _ = try await target.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit())

        let restored = try await target.walletCollections()
        XCTAssertEqual(restored, previous + Array(sourceWallets.prefix(1)))
        let wallet = try XCTUnwrap(restored.last)
        let edited = try await target.receipt(id: included.id)
        XCTAssertTrue(wallet.membership()(try XCTUnwrap(edited)))
        XCTAssertFalse(wallet.membership()(excluded))
        XCTAssertTrue(wallet.membership()(newLocalReceipt))
        let second = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        XCTAssertFalse(second.hasAdditions)
        XCTAssertEqual(second.wallets?.skipped, 3)
        try await source.close()
        try await target.close()
    }

    func testWalletRestoreRejectsInvalidCollectionsAndChangedPreview() async throws {
        let source = try store(), target = try store(key: 0x74)
        let wallet = ReceiptWalletCollection(id: UUID(), title: "Grocery", color: .ivory, receipts: [])
        await fails(try customArchive(records: [], version: 3, walletCount: 2, wallets: [wallet]), expected: .invalidArchive)
        await fails(try customArchive(records: [], version: 2, walletCount: 1, wallets: [wallet]), expected: .invalidArchive)
        await fails(try customArchive(records: [], version: 3, walletCount: 2, wallets: [wallet, wallet]), expected: .invalidArchive)
        var invalid = wallet
        invalid.excludedReceipts = [UUID()]
        await fails(try customArchive(records: [], version: 3, walletCount: 1, wallets: [invalid]), expected: .invalidArchive)
        invalid = wallet
        invalid.rule = .init(merchants: [.all])
        await fails(try customArchive(records: [], version: 3, walletCount: 1, wallets: [invalid]), expected: .invalidArchive)
        invalid = wallet
        invalid.title = "Favorites"
        await fails(try customArchive(records: [], version: 3, walletCount: 1, wallets: [invalid]), expected: .invalidArchive)

        _ = try await source.changeWalletCollections(.create(id: wallet.id, title: wallet.title, color: wallet.color, receipts: []))
        let prepared = try await prepare(backup(source))
        let preview = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        XCTAssertEqual(preview.wallets?.additions, [wallet])
        XCTAssertTrue(preview.hasAdditions)
        let local = try await target.changeWalletCollections(.create(id: UUID(), title: wallet.title, color: .brown, receipts: []))
        do {
            _ = try await target.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit())
            XCTFail("A new name collision must require a fresh preview")
        } catch { XCTAssertEqual(error as? ReceiptBackupError, .changedPreview) }
        let kept = try await target.walletCollections()
        XCTAssertEqual(kept, local)
        try await source.close()
        try await target.close()
    }

    func testPendingCapturesRemainLocalAndRejectedArchivesDoNotChangeDestination() async throws {
        let source = try store(), target = try store(key: 0x83)
        let draft = try await record(source)
        let local = try await record(target, finalized: true)
        let bytes = try SyntheticFixture.imageData()
        let pending = ReceiptImportCheckpoint(id: UUID(), fromCamera: true, adjustment: .init(),
            step: 0, useAI: false, covers: [], review: nil, quickRead: .queued)
        try await source.saveQuickCapture(pending, bytes: bytes)
        let url = try await backup(source)
        try await source.close()
        let prepared = try await prepare(url)
        XCTAssertEqual(prepared.manifest.receiptCount, 1)
        let lease = ReceiptOperationPermit()
        let preview = try await target.previewBackup(prepared, permit: lease)
        _ = try await target.mergeBackup(prepared, expected: preview, permit: lease)
        let hasPending = try await target.hasPendingImport()
        XCTAssertFalse(hasPending)

        let separate = ReceiptImportCheckpoint(id: UUID(), fromCamera: true, adjustment: .init(),
            step: 0, useAI: false, covers: [], review: nil, quickRead: .queued)
        try await target.saveQuickCapture(separate, bytes: bytes)
        await fails(url, expected: .authentication, password: "wrong-fictional-password")
        let damaged = try directory().appendingPathComponent("truncated.slipletbackup")
        try Data(contentsOf: url).dropLast().write(to: damaged)
        await fails(damaged)
        let remaining = try await target.receipts()
        XCTAssertEqual(remaining.count, 2)
        XCTAssertTrue(remaining.contains(local))
        XCTAssertTrue(remaining.contains(draft))
        let checkpoint = try await target.readPendingImport().0
        XCTAssertEqual(checkpoint, separate)
        try await target.close()
    }

    func testTrashPreservesSplitOverridesAndOriginalButStaysOutOfBackup() async throws {
        let source = try store(), permit = ReceiptOperationPermit()
        let saved = try await record(source, finalized: true)
        let included = UUID(), excluded = UUID()
        _ = try await source.changeWalletCollections(.create(id: included, title: "Include", color: .black, receipts: [saved.id]))
        _ = try await source.changeWalletCollections(.create(id: excluded, title: "Exclude", color: .ivory, receipts: []))
        let wallets = try await source.changeWalletCollections(.assign(receipts: [saved.id], changes: [excluded: false]))
        let date = try ReceiptDate(year: 2031, month: 3, day: 8)
        try await source.setReturnReminder(.init(token: UUID(), returnBy: date, notifyAt: .distantFuture), for: saved.id)
        let old = try await prepare(backup(source))
        let entry = try await source.moveToTrash(saved, permit: permit)
        let hidden = try await source.receipt(id: saved.id)
        XCTAssertNil(hidden)
        do { _ = try await source.originalImage(receiptID: saved.id); XCTFail("Hidden original accessible") }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .notFound) }
        let current = try await prepare(backup(source))
        XCTAssertEqual(current.manifest.receiptCount, 0)
        XCTAssertNil(current.manifest.returnCount)
        let preview = try await source.previewBackup(old, permit: permit)
        XCTAssertEqual(preview.skipped, 1)
        _ = try await source.mergeBackup(old, expected: preview, permit: permit)
        let active = try await source.receipts()
        XCTAssertTrue(active.isEmpty)
        let folder = await source.directory
        try await source.close()
        let reopened = try ReceiptStore(directory: folder, keyProvider: ReceiptBackupTemporaryKey(bytes: Data(repeating: 0x41, count: 32)))
        let trash = try await reopened.recentlyDeleted(permit: permit)
        XCTAssertEqual(trash, [entry])
        try await reopened.changeTrash(entry, action: .restore, permit: permit)
        let recovered = try await reopened.receipt(id: saved.id)
        let image = try await reopened.originalImage(receiptID: saved.id)
        let restoredWallets = try await reopened.walletCollections()
        let reminders = try await reopened.returnReminders()
        XCTAssertEqual(recovered, saved)
        XCTAssertEqual(image, try SyntheticFixture.imageData())
        XCTAssertEqual(restoredWallets, wallets)
        XCTAssertEqual(reminders[saved.id]?.returnBy, date)
        XCTAssertNil(reminders[saved.id]?.notifyAt)
        try await reopened.close()
    }

    func testTrashExpiryStaleEraseAndPurge() async throws {
        let source = try store(), permit = ReceiptOperationPermit()
        let first = try await record(source), second = try await record(source)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let previous = try await source.moveToTrash(first, now: start, permit: permit)
        try await source.changeTrash(previous, action: .restore, now: start, permit: permit)
        let entry = try await source.moveToTrash(first, now: start, permit: permit)
        do { try await source.changeTrash(previous, action: .erase, permit: permit); XCTFail("Stale erase") }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .editConflict) }
        let expiry = start.addingTimeInterval(30 * 86_400)
        let remaining = try await source.recentlyDeleted(now: expiry.addingTimeInterval(-1), permit: permit)
        XCTAssertEqual(remaining, [entry])
        do { try await source.changeTrash(entry, action: .restore, now: expiry, permit: permit); XCTFail("Expired restore") }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .notFound) }
        let cleared = try await source.recentlyDeleted(now: expiry, permit: permit)
        XCTAssertTrue(cleared.isEmpty)
        let other = try await source.receipts()
        XCTAssertEqual(other, [second])
        let secondEntry = try await source.moveToTrash(second, permit: permit)
        try await source.changeTrash(secondEntry, action: .erase, permit: permit)
        let folder = await source.directory
        try await source.close()
        let db = try ReceiptSQLiteDatabase(url: folder.appendingPathComponent("receipts.sqlite"), create: false)
        XCTAssertEqual(try db.integer("SELECT count(*) FROM assets"), 0)
        XCTAssertEqual(try db.integer("SELECT count(*) FROM receipts"), 0)
        XCTAssertEqual(try db.integer("SELECT count(*) FROM metadata WHERE name GLOB 'trash/*'"), 0)
        try db.close()
    }

    func testTrashRollbackAndFullErase() async throws {
        let source = try store(), permit = ReceiptOperationPermit()
        let saved = try await record(source)
        let folder = await source.directory
        try await source.close()
        let key = ReceiptBackupTemporaryKey(bytes: Data(repeating: 0x41, count: 32))
        let failing = try ReceiptStore(directory: folder, keyProvider: key) { point in
            if point == .afterDelete { throw ReceiptStoreError.injectedFailure }
        }
        do { try await failing.moveToTrash(saved, permit: permit); XCTFail("Failed move committed") }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .injectedFailure) }
        let kept = try await failing.receipt(id: saved.id)
        XCTAssertEqual(kept, saved)
        try await failing.close()
        let reopened = try ReceiptStore(directory: folder, keyProvider: key)
        try await reopened.moveToTrash(saved, permit: permit)
        try await reopened.purgeAllReceipts()
        let remaining = try await reopened.recentlyDeleted(permit: permit)
        XCTAssertTrue(remaining.isEmpty)
        try await reopened.close()
    }

    func testMixedRecoveryAcrossKeysAndReplayOfOlderBackup() async throws {
        let source = try store(), target = try store(key: 0x81)
        let draft = try await record(source)
        let older = try await backup(source)
        var fields = draft.current.fields
        fields.merchant = "FICTIONAL CORRECTION"
        let revised = try await source.revise(id: draft.id, expectedRevision: draft.current.id, fields: fields)
        let split = try await record(source, finalized: true)
        let wallets = try await source.changeWalletCollections(
            .create(id: UUID(), title: "Fixture", color: .black, receipts: [draft.id, split.id]))
        let item = ShoppingList.Item(name: "Fixture item")
        _ = try await source.changeShoppingList(.insert(item, at: 0))
        let date = try ReceiptDate(year: 2032, month: 1, day: 1)
        try await source.setReturnReminder(.init(token: UUID(), returnBy: date, notifyAt: nil), for: split.id)
        let latest = try await backup(source)
        try await source.close()

        let permit = ReceiptOperationPermit()
        let archive = try await prepare(latest)
        XCTAssertEqual(archive.manifest.version, 4)
        let first = try await target.previewBackup(archive, permit: permit)
        XCTAssertEqual(first.added, 2)
        XCTAssertEqual(first.shopping?.added, 1)
        XCTAssertEqual(first.wallets?.added, 1)
        XCTAssertEqual(first.returns.count, 1)
        _ = try await target.mergeBackup(archive, expected: first, permit: permit)
        let replay = try await target.previewBackup(archive, permit: permit)
        XCTAssertEqual(replay.skipped, 2)
        XCTAssertEqual(replay.conflicts, 0)
        XCTAssertFalse(replay.hasAdditions)
        XCTAssertTrue(replay.returns.isEmpty)
        _ = try await target.mergeBackup(archive, expected: replay, permit: permit)

        let old = try await prepare(older)
        XCTAssertEqual(old.manifest.version, 1)
        let stale = try await target.previewBackup(old, permit: permit)
        XCTAssertEqual(stale, .init(total: 1, added: 0, skipped: 1, conflicts: 1))
        _ = try await target.mergeBackup(old, expected: stale, permit: permit)
        let records = try await target.receipts()
        XCTAssertEqual(records.count, 2)
        for expected in [revised, split] {
            XCTAssertEqual(records.first { $0.id == expected.id }, expected)
            let bytes = try await target.originalImage(receiptID: expected.id)
            XCTAssertEqual(Data(SHA256.hash(data: bytes)), expected.asset.sha256)
        }
        let restoredWallets = try await target.walletCollections()
        let shopping = try await target.shoppingList()
        let reminders = try await target.returnReminders()
        XCTAssertEqual(restoredWallets, wallets)
        XCTAssertEqual(shopping.items, [item])
        XCTAssertEqual(reminders.count, 1)
        XCTAssertEqual(reminders[split.id]?.returnBy, date)
        try await target.close()
    }

    func testOccupiedStoreSurvivesNoSpaceAndCancellationBeforeCommit() async throws {
        let source = try store()
        let incoming = try await record(source)
        _ = try await source.changeShoppingList(.insert(.init(name: "Incoming"), at: 0))
        _ = try await source.changeWalletCollections(
            .create(id: UUID(), title: "Incoming", color: .black, receipts: [incoming.id]))
        let prepared = try await prepare(backup(source))
        try await source.close()
        let folder = try directory()
        let key = ReceiptBackupTemporaryKey(bytes: Data(repeating: 0x82, count: 32))
        let initial = try ReceiptStore(directory: folder, keyProvider: key)
        let existing = try await record(initial, finalized: true)
        try await initial.close()
        for cancel in [false, true] {
            let permit = ReceiptOperationPermit()
            let target = try ReceiptStore(directory: folder, keyProvider: key) { point in
                guard point == .beforeCommit else { return }
                if cancel { permit.revoke() } else { throw POSIXError(.ENOSPC) }
            }
            let preview = try await target.previewBackup(prepared, permit: permit)
            XCTAssertEqual(preview.added, 1)
            do {
                _ = try await target.mergeBackup(prepared, expected: preview, permit: permit)
                XCTFail("Interrupted restore committed")
            } catch {
                if cancel { XCTAssertTrue(error is CancellationError) }
                else { XCTAssertEqual((error as? POSIXError)?.code, .ENOSPC) }
            }
            try await target.close()
            let reopened = try ReceiptStore(directory: folder, keyProvider: key)
            let saved = try await reopened.receipts()
            let image = try await reopened.originalImage(receiptID: existing.id)
            let list = try await reopened.shoppingList()
            let wallets = try await reopened.walletCollections()
            XCTAssertEqual(saved, [existing])
            XCTAssertEqual(Data(SHA256.hash(data: image)), existing.asset.sha256)
            XCTAssertTrue(list.items.isEmpty)
            XCTAssertTrue(wallets.isEmpty)
            try await reopened.close()
        }
    }

    func testMergeIsIdempotentAndDivergentExistingEditsWin() async throws {
        let source = try store(), target = try store(key: 0x71), old = try await record(source)
        let prepared = try await prepare(backup(source))
        let first = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        _ = try await target.mergeBackup(prepared, expected: first, permit: ReceiptOperationPermit())
        let same = try await target.previewBackup(prepared, permit: ReceiptOperationPermit()); XCTAssertEqual(same.skipped, 1); XCTAssertEqual(same.conflicts, 0)
        var fields = old.current.fields; fields.merchant = "FICTIONAL LOCAL EDIT"
        let edited = try await target.revise(id: old.id, expectedRevision: old.current.id, fields: fields)
        let divergent = try await target.previewBackup(prepared, permit: ReceiptOperationPermit()); XCTAssertEqual(divergent.conflicts, 1)
        _ = try await target.mergeBackup(prepared, expected: divergent, permit: ReceiptOperationPermit())
        let kept = try await target.receipt(id: old.id); XCTAssertEqual(kept, edited)
        let all = try await target.receipts(); XCTAssertEqual(all.count, 1)
        try await source.close(); try await target.close()
    }
    func testWrongPasswordTamperTruncateAppendReorderAndChangedSaltFail() async throws {
        let source = try store(); _ = try await record(source)
        let originalURL = try await backup(source), bytes = try Data(contentsOf: originalURL)
        await fails(originalURL, expected: .authentication, password: "wrong-fictional-password")
        var tag = bytes; tag[tag.count - 1] ^= 1
        var salt = bytes; salt[ReceiptBackupArchive.magic.count] ^= 1
        let frameStart = ReceiptBackupArchive.headerBytes
        let size = bytes[frameStart..<(frameStart + 4)].reduce(0) { ($0 << 8) | Int($1) }
        let firstEnd = frameStart + 4 + size
        var reordered = bytes.prefix(frameStart); reordered.append(bytes[firstEnd...]); reordered.append(bytes[frameStart..<firstEnd])
        for variant in [tag, salt, Data(bytes.dropLast()), bytes + Data([0]), Data(reordered)] {
            let url = try directory().appendingPathComponent("damaged.slipletbackup"); try variant.write(to: url)
            await fails(url)
        }
        try await source.close()
    }
    #if targetEnvironment(simulator)
    func testBackupBeyondLegacySizeRoundTripsEveryOriginal() async throws {
        let source = try store()
        let fixture = SplitFixture.record(amounts: [101, 200], adjustments: [(.tax, 3)])
        // Padding after the PNG end marker exercises large files without a large raster.
        var bytes = try SyntheticFixture.imageData()
        bytes.append(Data(repeating: 0, count: 16 * 1024 * 1024))
        var originals = [UUID: Data]()
        for index in 0..<16 {
            bytes[bytes.count - 1] = UInt8(index)
            let record = try await source.create(extraction: fixture.original, originalImage: bytes, mediaType: "image/png")
            originals[record.id] = record.asset.sha256
        }
        let usage = try await source.storageUsage()
        XCTAssertGreaterThan(usage.originals, 256 * 1024 * 1024)
        let file = try await backup(source)
        try await source.close()
        XCTAssertGreaterThan(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0, 256 * 1024 * 1024)
        let staged = try await prepare(file)
        let destination = try store(key: 0x75)
        let preview = try await destination.previewBackup(staged, permit: ReceiptOperationPermit())
        XCTAssertEqual(preview.added, originals.count)
        _ = try await destination.mergeBackup(staged, expected: preview, permit: ReceiptOperationPermit())
        for (id, digest) in originals {
            let restored = try await destination.originalImage(receiptID: id)
            XCTAssertEqual(Data(SHA256.hash(data: restored)), digest)
        }
        try await destination.close()
    }
    #endif

    func testShortAndUnrelatedFilesFailBeforeStagingAndValidRetrySucceeds() async throws {
        let file = try directory().appendingPathComponent("selection")
        try Data([1, 2]).write(to: file)
        await fails(file, expected: .invalidArchive)
        try Data(repeating: 0, count: 2_097_152).write(to: file)
        let progress = ReceiptBackupProgress(.opening)
        do {
            _ = try await ReceiptBackupPreparation.prepare(url: file, password: password,
                                                          permit: ReceiptOperationPermit(), progress: progress)
            XCTFail("Unrelated file accepted")
        } catch {
            XCTAssertEqual(error as? ReceiptBackupError, .unsupported)
            XCTAssertEqual(progress.snapshot.phase, .opening)
        }
        let source = try store()
        _ = try await record(source)
        let valid = try await backup(source)
        let prepared = try await ReceiptBackupPreparation.prepare(url: valid, password: password,
                                                                 permit: ReceiptOperationPermit(), progress: progress)
        XCTAssertEqual(prepared.manifest.receiptCount, 1)
        XCTAssertEqual(progress.snapshot.phase, .checking)
        XCTAssertEqual(progress.snapshot.completed, 1)
        XCTAssertEqual(progress.snapshot.total, 1)
        try await source.close()
    }

    func testBackupStorageErrorsGiveRecoveryInstructions() {
        for error in [CocoaError(.fileWriteOutOfSpace) as Error, POSIXError(.ENOSPC)] {
            XCTAssertTrue(ReceiptWorkspace.backupErrorMessage(error).contains("Free space"))
        }
    }

    func testMalformedLengthsUnknownVersionAndLimitsFailBeforeUnboundedRead() async throws {
        let source = try store(); let url = try await backup(source), original = try Data(contentsOf: url)
        var unknown = original; unknown[0] ^= 1
        let unknownURL = try directory().appendingPathComponent("unknown.slipletbackup"); try unknown.write(to: unknownURL)
        await fails(unknownURL, expected: .unsupported)
        var largeFrame = original; let p = ReceiptBackupArchive.headerBytes
        largeFrame.replaceSubrange(p..<(p + 4), with: [255, 255, 255, 255])
        let bad = try directory().appendingPathComponent("length.slipletbackup"); try largeFrame.write(to: bad)
        await fails(bad, expected: .limit)
        let tooMany = try customArchive(records: [], count: 1_001); await fails(tooMany, expected: .limit)
        let future = try customArchive(records: [], schema: 3); await fails(future, expected: .unsupported)
        let huge = try directory().appendingPathComponent("oversized.slipletbackup")
        FileManager.default.createFile(atPath: huge.path, contents: Data())
        let h = try FileHandle(forWritingTo: huge); try h.truncate(atOffset: UInt64(ReceiptBackupArchive.maximumBytes + 1)); try h.close()
        await fails(huge, expected: .limit)
        XCTAssertThrowsError(try ReceiptBackupArchive.validatePassword("short"))
        XCTAssertThrowsError(try ReceiptBackupArchive.validatePassword(String(repeating: "界", count: 400)))
        try await source.close()
    }
    func testAuthenticatedDuplicateReceiptAndAssetOwnersAreRejected() async throws {
        let source = try store(), a = try await record(source), b = try await record(source), bytes = try SyntheticFixture.imageData()
        await fails(try customArchive(records: [(a, bytes), (a, bytes)]), expected: .invalidArchive)
        let sharedAsset = ReceiptRecord(id: b.id, createdAt: b.createdAt, updatedAt: b.updatedAt, original: b.original, asset: a.asset, revisions: b.revisions)
        await fails(try customArchive(records: [(a, bytes), (sharedAsset, bytes)]), expected: .invalidArchive)
        try await source.close()
    }
    func testAuthenticatedInvalidImageDigestReviewInputAndFinalizedSplitAreRejected() async throws {
        let source = try store(), a = try await record(source), bytes = try SyntheticFixture.imageData()
        await fails(try customArchive(records: [(a, Data("not an image".utf8))]), expected: .invalidArchive)
        var revisions = a.revisions
        var input = ReceiptReviewDraft(fields: a.current.fields); input.merchant = "DIFFERENT FICTIONAL MERCHANT"
        revisions[revisions.count - 1].reviewInput = try JSONEncoder().encode(input)
        let inconsistent = ReceiptRecord(id: a.id, createdAt: a.createdAt, updatedAt: a.updatedAt, original: a.original, asset: a.asset, revisions: revisions)
        await fails(try customArchive(records: [(inconsistent, bytes)]), expected: .invalidArchive)
        var finalized = a; finalized.splitPlan = ReceiptSplitPlan(finalizedRevision: UUID())
        await fails(try customArchive(records: [(finalized, bytes)]), expected: .invalidArchive)
        let fake = Data("not an encoded image".utf8)
        let asset = ReceiptAsset(id: a.asset.id, mediaType: "image/png", byteCount: fake.count, sha256: Data(SHA256.hash(data: fake)))
        let badImage = ReceiptRecord(id: a.id, createdAt: a.createdAt, updatedAt: a.updatedAt, original: a.original, asset: asset, revisions: a.revisions)
        await fails(try customArchive(records: [(badImage, fake)]))
        try await source.close()
    }
    func testAssetCollisionWithExistingWalletRejectsEntireMerge() async throws {
        let source = try store(), target = try store(key: 0x61), a = try await record(source), b = try await record(target)
        let conflicting = ReceiptRecord(id: a.id, createdAt: a.createdAt, updatedAt: a.updatedAt, original: a.original, asset: b.asset, revisions: a.revisions)
        let prepared = try await prepare(customArchive(records: [(conflicting, SyntheticFixture.imageData())]))
        do { _ = try await target.previewBackup(prepared, permit: ReceiptOperationPermit()); XCTFail("Ownership collision accepted") }
        catch { XCTAssertEqual(error as? ReceiptBackupError, .assetCollision) }
        let kept = try await target.receipts(); XCTAssertEqual(kept, [b]); try await source.close(); try await target.close()
    }
    func testPreviewBecomesStaleAndCommitFailureRollsBackEveryNewRecordAndAsset() async throws {
        let source = try store(); _ = try await record(source); _ = try await record(source)
        let prepared = try await prepare(backup(source))
        let target = try store(key: 0x62, fault: { point in if point == .beforeCommit { throw ReceiptStoreError.injectedFailure } })
        let preview = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        do { _ = try await target.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit()); XCTFail("Failed commit survived") }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .injectedFailure) }
        let all = try await target.receipts(); XCTAssertTrue(all.isEmpty)
        try await target.close()
        let targetDirectory = await target.directory
        let db = try ReceiptSQLiteDatabase(url: targetDirectory.appendingPathComponent("receipts.sqlite"), create: false)
        XCTAssertEqual(try db.integer("SELECT count(*) FROM assets"), 0); try db.close()
        let other = try store(key: 0x64)
        _ = try await other.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit())
        do { _ = try await other.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit()); XCTFail("Stale preview accepted") }
        catch { XCTAssertEqual(error as? ReceiptBackupError, .changedPreview) }
        try await source.close(); try await other.close()
    }
    func testCancellationDuringMergeRollsBackAndRevokedExportDoesNotWrite() async throws {
        let source = try store(); _ = try await record(source); _ = try await record(source)
        let prepared = try await prepare(backup(source)), lease = ReceiptOperationPermit()
        let target = try store(key: 0x63, fault: { point in if point == .afterReceiptWrite { lease.revoke() } })
        let preview = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        do { _ = try await target.mergeBackup(prepared, expected: preview, permit: lease); XCTFail("Revoked restore committed") }
        catch { XCTAssertTrue(error is CancellationError) }
        let all = try await target.receipts(); XCTAssertTrue(all.isEmpty)
        let output = try directory().appendingPathComponent("cancelled.slipletbackup")
        do { try await source.exportBackup(to: output, password: password, permit: lease); XCTFail("Revoked export wrote") }
        catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        try await source.close(); try await target.close()
    }
    func testEmptyLegacyNilDraftAndRandomizedExports() async throws {
        let source = try store(), empty = try await prepare(backup(source)); XCTAssertEqual(empty.manifest.receiptCount, 0)
        let fixture = SplitFixture.record(amounts: [101], adjustments: [])
        let legacy = try await source.create(extraction: fixture.original, originalImage: SyntheticFixture.imageData(), mediaType: "image/png")
        XCTAssertNil(legacy.current.reviewInput)
        let a = try await backup(source), b = try await backup(source)
        XCTAssertNotEqual(try Data(contentsOf: a), try Data(contentsOf: b))
        let prepared = try await prepare(a), target = try store(key: 0x65)
        let preview = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        _ = try await target.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit())
        let loaded = try await target.receipt(id: legacy.id); XCTAssertEqual(loaded, legacy)
        XCTAssertFalse(ReceiptCompletion.isComplete(try XCTUnwrap(loaded)))
        try await source.close(); try await target.close()
    }
    func testExportSnapshotDetectsChangesBeforeFilesCallbackAndAfterReopen() async throws {
        let folder = try directory()
        let key = ReceiptBackupTemporaryKey(bytes: Data(repeating: 0x95, count: 32))
        let source = try ReceiptStore(directory: folder, keyProvider: key)
        let draft = try await record(source)
        let older = try await backup(source)
        let file = try directory().appendingPathComponent("current.slipletbackup")
        let snapshot = try await source.exportBackup(to: file, password: password, permit: ReceiptOperationPermit())
        let generated = try await source.backupStatus()
        XCTAssertNil(generated.history)
        _ = try await source.organize(id: draft.id, expectedRevision: draft.current.id, action: .star)
        let exportedAt = Date()
        try await source.recordBackupExport(snapshot, at: exportedAt)
        let changed = try await source.backupStatus()
        XCTAssertTrue(changed.changed)
        let prior = try await prepare(older)
        let priorResult = try await source.recordVerification(prior, permit: ReceiptOperationPermit())
        XCTAssertTrue(priorResult.contains("Older"))
        let before = try await source.backupStatus()
        XCTAssertNil(before.history?.verifiedAt)
        let valid = try await prepare(file)
        let cancelled = ReceiptOperationPermit()
        cancelled.revoke()
        do { _ = try await source.recordVerification(valid, permit: cancelled); XCTFail("Cancelled verification recorded") }
        catch { XCTAssertTrue(error is CancellationError) }
        let afterCancel = try await source.backupStatus()
        XCTAssertEqual(before, afterCancel)
        _ = try await source.recordVerification(valid, permit: ReceiptOperationPermit())
        try await source.close()
        let reopened = try ReceiptStore(directory: folder, keyProvider: key)
        let status = try await reopened.backupStatus()
        XCTAssertEqual(status.history?.exportedAt, exportedAt)
        XCTAssertNotNil(status.history?.verifiedAt)
        XCTAssertTrue(status.changed)
        let fresh = try directory().appendingPathComponent("fresh.slipletbackup")
        let next = try await reopened.exportBackup(to: fresh, password: password, permit: ReceiptOperationPermit())
        try await reopened.recordBackupExport(next, at: Date())
        let reset = try await reopened.backupStatus()
        XCTAssertFalse(reset.changed)
        XCTAssertNil(reset.history?.verifiedAt)
        _ = try await reopened.changeShoppingList(.insert(.init(name: "Local"), at: 0))
        let shopping = try await reopened.backupStatus()
        XCTAssertTrue(shopping.changed)
        try await reopened.close()
    }

    func testFilesCancellationAndVerificationNeverRestoreRecords() async throws {
        let workspace = ReceiptWorkspace(directory: try directory(), keyProvider: ReceiptBackupTemporaryKey(bytes: Data(repeating: 0x96, count: 32)))
        workspace.activate(protectedDataAvailable: true)
        defer { workspace.suspend() }
        for _ in 0..<200 where workspace.availability != .ready { try await Task.sleep(for: .milliseconds(20)) }
        for saved in [false, true] {
            workspace.beginBackupExport(password: password)
            for _ in 0..<300 where workspace.backupBusy { try await Task.sleep(for: .milliseconds(20)) }
            let generated = try XCTUnwrap(workspace.backupExportURL)
            let selected = try directory().appendingPathComponent("chosen.slipletbackup")
            if saved { try FileManager.default.copyItem(at: generated, to: selected) }
            workspace.finishBackupExport(saved: saved)
            for _ in 0..<100 where saved && workspace.backupStatus?.history == nil { try await Task.sleep(for: .milliseconds(20)) }
            await workspace.refreshBackupStatus()
            XCTAssertEqual(workspace.backupStatus?.history != nil, saved)
            XCTAssertFalse(FileManager.default.fileExists(atPath: generated.path))
            guard saved else { continue }
            workspace.prepareBackupRestore(url: selected, password: password, verifyOnly: true)
            for _ in 0..<300 where workspace.backupBusy { try await Task.sleep(for: .milliseconds(20)) }
            await workspace.refreshBackupStatus()
            XCTAssertNotNil(workspace.backupStatus?.history?.verifiedAt)
            XCTAssertFalse(workspace.backupStatus?.changed ?? true)
        }
        let other = try store()
        _ = try await record(other)
        let foreign = try await backup(other)
        try await other.close()
        let original = workspace.backupStatus
        for supplied in ["incorrect-fictional-password", password] {
            workspace.prepareBackupRestore(url: foreign, password: supplied, verifyOnly: true)
            for _ in 0..<300 where workspace.backupBusy { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertEqual(workspace.backupMessage?.contains("Backup verified"), supplied == password)
            XCTAssertNil(workspace.backupPreview)
            workspace.confirmBackupRestore()
            XCTAssertFalse(workspace.saving)
            XCTAssertTrue(workspace.receipts.isEmpty)
            await workspace.refreshBackupStatus()
            XCTAssertEqual(workspace.backupStatus, original)
        }
    }

    func testWorkspaceConfirmedRestoreCancellationReleasesSavingAndRefreshesWallet() async throws {
        let source = try store(); _ = try await record(source)
        let archive = try await backup(source), url = try directory()
        let provider = ReceiptBackupTemporaryKey(bytes: Data(repeating: 0x68, count: 32))
        let workspace = ReceiptWorkspace(directory: url, keyProvider: provider)
        workspace.activate(protectedDataAvailable: true)
        for _ in 0..<100 { if workspace.availability == .ready { break }; try await Task.sleep(for: .milliseconds(20)) }
        workspace.prepareBackupRestore(url: archive, password: password)
        for _ in 0..<200 { if workspace.backupPreview != nil { break }; try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(workspace.backupPreview)
        workspace.confirmBackupRestore(); XCTAssertTrue(workspace.saving)
        workspace.cancelBackup(); XCTAssertFalse(workspace.saving); XCTAssertFalse(workspace.backupBusy)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(workspace.active); XCTAssertEqual(workspace.availability, .ready)
        let observed = try ReceiptStore(directory: url, keyProvider: provider)
        let records = try await observed.receipts(); XCTAssertEqual(workspace.receipts, records)
        try await observed.close(); workspace.suspend(); try await source.close()
    }
    func testWorkspaceCancellationAndSuspensionClearBackupStateWithoutWalletLoss() async throws {
        let url = try directory(), provider = ReceiptBackupTemporaryKey(bytes: Data(repeating: 0x66, count: 32))
        let workspace = ReceiptWorkspace(directory: url, keyProvider: provider)
        workspace.activate(protectedDataAvailable: true)
        for _ in 0..<100 { if workspace.availability == .ready { break }; try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(workspace.availability, .ready)
        workspace.beginBackupExport(password: password)
        let previous = workspace.backupProgress
        XCTAssertNotNil(previous)
        workspace.cancelBackup()
        XCTAssertNil(workspace.backupProgress)
        XCTAssertNil(workspace.backupExportURL); XCTAssertFalse(workspace.backupBusy); XCTAssertTrue(workspace.active)
        workspace.beginBackupExport(password: password)
        XCTAssertFalse(previous === workspace.backupProgress)
        workspace.suspend()
        XCTAssertNil(workspace.backupProgress)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(workspace.backupExportURL); XCTAssertNil(workspace.backupPreview); XCTAssertNil(workspace.backupMessage)
        XCTAssertFalse(workspace.backupBusy); XCTAssertFalse(workspace.saving)
    }
}
