import XCTest
@testable import Sliplet

@MainActor final class ReceiptBulkTagTests: XCTestCase {
    func testBatchAddsOnlyMissingTagsAndPreservesEachRecord() async throws {
        let directory = URL.temporaryDirectory.appendingPathComponent("Sliplet-bulk-tags-test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: SearchFixture.Key())
        let first = try await create(in: store)
        let second = try await create(in: store)
        let unselected = try await create(in: store)
        _ = try await store.setTags(id: first.id, expected: [], tags: ["Work", "Existing"])
        _ = try await store.setNote(id: second.id, expectedNote: nil, note: "Fictional note")
        _ = try await store.organize(id: second.id, expectedRevision: second.current.id, action: .archive)

        let selected: Set<UUID> = [first.id, second.id]
        let updated = try await store.addTags(["WORK", "Reimbursement"], to: selected)
        let changedFirst = try XCTUnwrap(updated.first { $0.id == first.id })
        let changedSecond = try XCTUnwrap(updated.first { $0.id == second.id })
        XCTAssertEqual(changedFirst.tags, ["Work", "Existing", "Reimbursement"])
        XCTAssertEqual(changedFirst.current.id, first.current.id)
        XCTAssertEqual(changedFirst.updatedAt, first.updatedAt)
        XCTAssertEqual(changedSecond.tags, ["WORK", "Reimbursement"])
        XCTAssertEqual(changedSecond.note, "Fictional note")
        XCTAssertTrue(changedSecond.isArchived)
        let skipped = try await store.receipt(id: unselected.id)
        XCTAssertEqual(skipped, unselected)
        let repeatBatch = try await store.addTags(["work", "reimbursement"], to: selected)
        XCTAssertTrue(repeatBatch.isEmpty)
    }

    func testBatchRollsBackOnLimitOrMissingReceipt() async throws {
        let directory = URL.temporaryDirectory.appendingPathComponent("Sliplet-bulk-tags-test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: SearchFixture.Key())
        let a = try await create(in: store)
        let b = try await create(in: store)
        let ordered = [a, b].sorted { $0.id.uuidString < $1.id.uuidString }
        let available = ordered[0], full = ordered[1]
        let tags = (1...ReceiptTags.maximumPerReceipt).map { "Fictional tag \($0)" }
        _ = try await store.setTags(id: full.id, expected: [], tags: tags)

        do {
            _ = try await store.addTags(["Another tag"], to: [available.id, full.id])
            XCTFail("A limit failure must roll back earlier writes in the batch")
        } catch { XCTAssertEqual(error as? ReceiptBulkTagError, .receiptAtLimit) }
        let afterLimit = try await store.receipt(id: available.id)
        XCTAssertEqual(afterLimit, available)
        let retained = try await store.receipt(id: full.id)
        XCTAssertEqual(retained?.tags, tags)

        try await store.delete(id: full.id)
        do {
            _ = try await store.addTags(["Another tag"], to: [available.id, full.id])
            XCTFail("A missing receipt must roll back earlier writes in the batch")
        } catch { XCTAssertEqual(error as? ReceiptStoreError, .notFound) }
        let afterDeletion = try await store.receipt(id: available.id)
        XCTAssertEqual(afterDeletion, available)
    }

    private func create(in store: ReceiptStore) async throws -> ReceiptRecord {
        try await store.create(extraction: SearchFixture.extraction(),
                               originalImage: SyntheticFixture.imageData(), mediaType: "image/png")
    }
}
