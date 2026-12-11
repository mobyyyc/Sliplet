import XCTest
@testable import Sliplet

@MainActor final class ReceiptNoteTests: XCTestCase {
    func testNoteSearchUpdatesWithoutRebuildingItemEvidence() throws {
        var record = SearchFixture.record()
        var index = ReceiptSearchIndex([record])
        XCTAssertTrue(index.results(query: "报销").isEmpty)
        record.organization = .init(note: "Café reimbursement\n公司报销 / OG")
        index.update([record])
        XCTAssertEqual(index.lastRebuiltDocumentCount, 0)
        for query in ["报销", "cafe reim", "corner reimbursement", "cafe OG"] {
            let match = try XCTUnwrap(index.results(query: query).first?.matches.first)
            XCTAssertEqual(match.basis, .note)
            XCTAssertNil(match.itemID)
            XCTAssertTrue(match.sourceLineIDs.isEmpty)
        }
        XCTAssertEqual(index.results(query: "organic milk").first?.matches.first?.basis, .corrected)
        XCTAssertTrue(index.results(query: "milk reimbursement").isEmpty)
        XCTAssertTrue(index.results(query: "cafe absent").isEmpty)

        record.organization?.archived = true
        index.update([record])
        XCTAssertTrue(index.results(query: "报销").isEmpty)
        XCTAssertTrue(index.hasArchivedMatch(query: "报销", collection: "All receipts", merchant: .all, month: .all, accepting: { _ in true }))
        XCTAssertEqual(index.results(query: "报销", includeArchived: true).map(\.id), [record.id])
        record.organization?.note = nil
        index.update([record])
        XCTAssertFalse(index.hasArchivedMatch(query: "报销", collection: "All receipts", merchant: .all, month: .all, accepting: { _ in true }))
    }

    func testEncryptedNoteSurvivesEditAndBackupAndRejectsStaleWriter() async throws {
        let directory = URL.temporaryDirectory.appendingPathComponent("Sliplet-fictional-note-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory.appendingPathComponent("source"), keyProvider: SearchFixture.Key())
        let original = try await store.create(extraction: SearchFixture.extraction(),
                                              originalImage: SyntheticFixture.imageData(), mediaType: "image/png")
        let note = "FICTIONAL REIMBURSEMENT 核对"
        let saved = try await store.setNote(id: original.id, expectedNote: nil, note: " \n" + note + "\n ")
        XCTAssertEqual(saved.note, note)
        XCTAssertEqual(saved.revisions, original.revisions)
        XCTAssertEqual(saved.updatedAt, original.updatedAt)

        let starred = try await store.organize(id: original.id, expectedRevision: original.current.id, action: .star)
        XCTAssertEqual(starred.note, note)
        let revised = try await store.revise(id: original.id, expectedRevision: original.current.id,
                                            fields: original.current.fields)
        XCTAssertEqual(revised.note, note)
        XCTAssertTrue(revised.isStarred)
        do {
            _ = try await store.setNote(id: original.id, expectedNote: nil, note: "Stale")
            XCTFail("The newer note must not be overwritten")
        } catch { XCTAssertEqual(error as? ReceiptStoreError, .editConflict) }
        do {
            _ = try await store.setNote(id: original.id, expectedNote: note, note: String(repeating: "a", count: 501))
            XCTFail("Oversized note must be rejected")
        } catch { XCTAssertEqual(error as? ReceiptStoreError, .sizeLimit) }

        let backup = directory.appendingPathComponent("wallet.slipletbackup")
        let password = "fictional-note-backup-password"
        let permit = ReceiptOperationPermit()
        try await store.exportBackup(to: backup, password: password, permit: permit)
        XCTAssertNil(try Data(contentsOf: backup).range(of: Data(note.utf8)))
        try await store.close()
        let database = directory.appendingPathComponent("source/receipts.sqlite")
        XCTAssertNil(try Data(contentsOf: database).range(of: Data(note.utf8)))

        let prepared = try await ReceiptBackupPreparation.prepare(url: backup, password: password, permit: permit)
        let target = try ReceiptStore(directory: directory.appendingPathComponent("target"), keyProvider: SearchFixture.Key())
        let preview = try await target.previewBackup(prepared, permit: permit)
        _ = try await target.mergeBackup(prepared, expected: preview, permit: permit)
        let found = try await target.receipt(id: original.id)
        XCTAssertEqual(found?.note, note)
        let cleared = try await target.setNote(id: original.id, expectedNote: note, note: "  ")
        XCTAssertNil(cleared.note)
        XCTAssertTrue(cleared.isStarred)
        XCTAssertEqual(cleared.revisions, revised.revisions)
    }
}
