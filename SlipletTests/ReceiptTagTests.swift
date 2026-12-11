import XCTest
@testable import Sliplet

@MainActor final class ReceiptTagTests: XCTestCase {
    func testTagIdentityAndLegacyOrganization() throws {
        let old = try JSONDecoder().decode(ReceiptOrganization.self, from: Data(#"{"archived":true,"starred":false,"note":"Fictional"}"#.utf8))
        XCTAssertTrue(old.archived)
        XCTAssertNil(old.tags)
        XCTAssertEqual(ReceiptTags.name("  Work\n expenses\t"), "Work expenses")
        XCTAssertEqual(ReceiptTags.uniqueNames(["Work", "work", "ＷＯＲＫ", "退货"]), ["Work", "退货"])
        XCTAssertFalse(ReceiptTags.validate(["Work", "WORK"]))
        XCTAssertFalse(ReceiptTags.validate(["", "Valid"]))
        XCTAssertFalse(ReceiptTags.validate(["Untrimmed "]))
        XCTAssertFalse(ReceiptTags.validate([String(repeating: "x", count: 33)]))
        XCTAssertFalse(ReceiptTags.validate((1...9).map { "Tag \($0)" }))
        XCTAssertTrue(ReceiptTags.validate(["报销", "For work"]))
    }

    func testCaseInsensitiveTagFilterCombinesWithSearchAndAmount() {
        let workspace = ReceiptWorkspace()
        var tagged = SearchFixture.record()
        tagged.organization = .init(tags: ["Reimbursement", "Work"])
        let untagged = SearchFixture.record()
        var alsoTagged = SearchFixture.record()
        alsoTagged.organization = .init(tags: ["reimbursement"])
        workspace.receipts = [tagged, untagged, alsoTagged]
        XCTAssertEqual(workspace.browseTags.map(ReceiptTags.key), ["reimbursement", "work"])
        XCTAssertEqual(workspace.walletReceipts.count, 3)

        workspace.browsingFilter.tag = "REIMBURSEMENT"
        XCTAssertEqual(Set(workspace.walletReceipts.map(\.id)), [tagged.id, alsoTagged.id])
        workspace.searchQuery = "milk"
        XCTAssertEqual(workspace.browsing.receiptCount, 2)
        workspace.browsingFilter.minimum = "3.01"
        XCTAssertEqual(workspace.browsing.receiptCount, 0)
        XCTAssertTrue(workspace.hasMatchOutsidePurchaseFilters)
        workspace.resetBrowseFilters()
        XCTAssertEqual(workspace.browsing.receiptCount, 3)
        XCTAssertEqual(workspace.walletReceipts.count, 3)
    }

    func testTagsSaveWithoutRevisingAndRestoreWithExistingNote() async throws {
        let directory = URL.temporaryDirectory.appendingPathComponent("Sliplet-fictional-tags-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory.appendingPathComponent("source"), keyProvider: SearchFixture.Key())
        let original = try await store.create(extraction: SearchFixture.extraction(),
                                              originalImage: SyntheticFixture.imageData(), mediaType: "image/png")
        let note = "Fictional reminder"
        _ = try await store.setNote(id: original.id, expectedNote: nil, note: note)
        let tags = ["Fictional reimbursement", "退货"]
        let tagged = try await store.setTags(id: original.id, expected: [], tags: tags)
        XCTAssertEqual(tagged.tags, tags)
        XCTAssertEqual(tagged.note, note)
        XCTAssertEqual(tagged.revisions, original.revisions)
        XCTAssertEqual(tagged.updatedAt, original.updatedAt)
        do {
            _ = try await store.setTags(id: original.id, expected: [], tags: ["Stale"])
            XCTFail("Stale tag edits must not overwrite newer edits")
        } catch { XCTAssertEqual(error as? ReceiptStoreError, .editConflict) }

        let archived = try await store.organize(id: original.id, expectedRevision: original.current.id, action: .archive)
        XCTAssertEqual(archived.tags, tags)
        let revised = try await store.revise(id: original.id, expectedRevision: original.current.id,
                                            fields: original.current.fields)
        XCTAssertEqual(revised.tags, tags)
        let backup = directory.appendingPathComponent("wallet.slipletbackup")
        let password = "fictional-tags-backup-password"
        let permit = ReceiptOperationPermit()
        try await store.exportBackup(to: backup, password: password, permit: permit)
        XCTAssertNil(try Data(contentsOf: backup).range(of: Data(tags[0].utf8)))
        try await store.close()
        let database = directory.appendingPathComponent("source/receipts.sqlite")
        XCTAssertNil(try Data(contentsOf: database).range(of: Data(tags[0].utf8)))

        let prepared = try await ReceiptBackupPreparation.prepare(url: backup, password: password, permit: permit)
        let target = try ReceiptStore(directory: directory.appendingPathComponent("target"), keyProvider: SearchFixture.Key())
        let preview = try await target.previewBackup(prepared, permit: permit)
        _ = try await target.mergeBackup(prepared, expected: preview, permit: permit)
        let restored = try await target.receipt(id: original.id)
        XCTAssertEqual(restored?.tags, tags)
        let cleared = try await target.setTags(id: original.id, expected: tags, tags: [])
        XCTAssertTrue(cleared.tags.isEmpty)
        XCTAssertTrue(cleared.isArchived)
        XCTAssertEqual(cleared.note, note)
    }
}
