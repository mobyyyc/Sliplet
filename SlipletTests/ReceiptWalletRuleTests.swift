import XCTest
@testable import Sliplet

@MainActor
final class ReceiptWalletRuleTests: XCTestCase {
    func testRulesMatchCurrentFieldsAndRespectManualExceptions() throws {
        var corner = SearchFixture.record()
        corner.organization = .init(tags: ["Trip"])
        let grove = record(merchant: "FICTIONAL GROVE", date: "2026-10-01", tags: ["TRIP"])
        let harbor = record(merchant: "FICTIONAL HARBOR", date: "2026-10-08", tags: ["Trip"])
        let wrongDate = record(merchant: "FICTIONAL GROVE", date: "2026-09-30", tags: ["Trip"])
        let wrongTag = record(merchant: "FICTIONAL GROVE", date: "2026-10-05", tags: ["Work"])
        let undated = record(merchant: "FICTIONAL GROVE", date: nil, tags: ["Trip"])
        let rule = ReceiptWalletRule(merchants: [.value("FICTIONAL CORNER MART"), .value("FICTIONAL GROVE")],
                                     tags: ["trip"], purchaseDate: .range(start: "2026-10-01", end: "2026-10-08"))
        var wallet = ReceiptWalletCollection(id: UUID(), title: "Trip", color: .brown, receipts: [], rule: rule)
        let records = [corner, grove, harbor, wrongDate, wrongTag, undated]
        XCTAssertEqual(records.filter(wallet.membership()).map(\.id), [corner.id, grove.id])

        wallet.assign([corner.id], include: false)
        wallet.assign([harbor.id], include: true)
        XCTAssertEqual(records.filter(wallet.membership()).map(\.id), [grove.id, harbor.id])
        let original = wallet
        wallet.rule = ReceiptWalletRule(merchants: [.value("FICTIONAL CORNER MART"), .value("FICTIONAL HARBOR")])
        let preview = ReceiptWalletRulePreview(records: records, current: original, proposed: wallet)
        XCTAssertTrue(preview.added.isEmpty)
        XCTAssertEqual(preview.removed.map(\.id), [grove.id])
        XCTAssertEqual(preview.total, 1)

        wallet.assign([corner.id], include: true)
        XCTAssertTrue(wallet.membership()(corner))
        XCTAssertNil(wallet.excludedReceipts)
        wallet.forgetReceipt(corner.id)
        XCTAssertFalse(wallet.receipts.contains(corner.id))
    }

    func testSavedFiltersRetainMonthMissingDateAndStoreAndTagMeaning() throws {
        var filter = ReceiptBrowsingFilter()
        filter.dateMode = .month
        filter.tag = "TRIP"
        let merchant = ReceiptHistoryChoice.value("FICTIONAL GROVE")
        let rule = try XCTUnwrap(ReceiptWalletRule.fromFilters(merchant: merchant, month: .value("2026-10"), filter: filter,
                                                              collection: "All receipts", includeArchived: false))
        let records = [
            record(merchant: "FICTIONAL GROVE", date: "2026-10-31", tags: ["Trip"]),
            record(merchant: "FICTIONAL GROVE", date: "2026-11-01", tags: ["Trip"]),
            record(merchant: "FICTIONAL GROVE", date: nil, tags: ["Trip"]),
            record(merchant: "FICTIONAL HARBOR", date: "2026-10-01", tags: ["Trip"]),
        ]
        XCTAssertEqual(records.filter(rule.predicate()).map(\.id), [records[0].id])
        let missing = try XCTUnwrap(ReceiptWalletRule.fromFilters(merchant: merchant, month: .missing, filter: filter,
                                                                 collection: "All receipts", includeArchived: false))
        XCTAssertEqual(records.filter(missing.predicate()).map(\.id), [records[2].id])
        XCTAssertNil(ReceiptWalletRule.fromFilters(merchant: merchant, month: .all, filter: filter,
                                                   collection: "Archive", includeArchived: false))
        filter.maximum = "9.99"
        XCTAssertNil(ReceiptWalletRule.fromFilters(merchant: merchant, month: .all, filter: filter,
                                                   collection: "All receipts", includeArchived: false))
        XCTAssertFalse(ReceiptWalletRule(purchaseDate: .range(start: "2026-01-02", end: "2026-01-01")).isValid)
    }

    func testLegacyWalletsAndRuleExceptionsSurviveEncryptedReopen() async throws {
        let legacyID = UUID(), receiptID = UUID()
        let legacyJSON = """
        {"id":"\(legacyID.uuidString)","title":"Fictional","color":"brown","receipts":["\(receiptID.uuidString)"]}
        """
        let legacy = try JSONDecoder().decode(ReceiptWalletCollection.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(legacy.receipts, [receiptID])
        XCTAssertNil(legacy.rule)
        XCTAssertNil(legacy.excludedReceipts)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: SearchFixture.Key())
        let bytes = try SyntheticFixture.imageData()
        let automatic = try await store.create(extraction: SearchFixture.extraction(), originalImage: bytes, mediaType: "image/png")
        let manual = try await store.create(extraction: SearchFixture.extraction(merchant: "FICTIONAL HARBOR"),
                                            originalImage: bytes, mediaType: "image/png")
        let rule = ReceiptWalletRule(merchants: [.value("FICTIONAL CORNER MART")])
        _ = try await store.changeWalletCollections(.create(id: legacyID, title: "Fictional", color: .brown, receipts: [], rule: rule))
        _ = try await store.changeWalletCollections(.assign(receipts: [automatic.id], changes: [legacyID: false]))
        _ = try await store.changeWalletCollections(.assign(receipts: [manual.id], changes: [legacyID: true]))
        try await store.close()

        let reopened = try ReceiptStore(directory: directory, keyProvider: SearchFixture.Key())
        let wallets = try await reopened.walletCollections()
        let saved = try XCTUnwrap(wallets.first)
        XCTAssertEqual(saved.rule, rule)
        XCTAssertEqual(saved.excludedReceipts, [automatic.id])
        XCTAssertEqual([automatic, manual].filter(saved.membership()).map(\.id), [manual.id])
        try await reopened.delete(id: automatic.id)
        let cleaned = try await reopened.walletCollections()
        XCTAssertNil(cleaned.first?.excludedReceipts)
        XCTAssertEqual(cleaned.first?.receipts, [manual.id])
    }

    private func record(merchant: String, date: String?, tags: [String]) -> ReceiptRecord {
        let source = SearchFixture.extraction(merchant: merchant, date: date.flatMap(ExactInput.date))
        return ReceiptRecord(id: UUID(), createdAt: source.capturedAt, updatedAt: source.capturedAt, original: source,
                             asset: .init(id: UUID(), mediaType: "image/png", byteCount: 1, sha256: Data(repeating: 0, count: 32)),
                             revisions: [.init(id: UUID(), createdAt: source.capturedAt, fields: source.fields, review: .draft)],
                             organization: .init(tags: tags))
    }
}
