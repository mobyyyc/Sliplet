import XCTest
@testable import Sliplet

@MainActor final class PurchaseLinkTests: XCTestCase {
    private struct Key: ReceiptStoreKeyProvider {
        func loadKey() throws -> Data? { Data(repeating: 0x73, count: 32) }
        func createKey() throws -> Data { Data(repeating: 0x73, count: 32) }
    }

    private func create(_ store: ReceiptStore, marker: UInt8, amount: Int64 = 500,
                        merchant: String = "FICTIONAL STORE", code: String? = "123",
                        name: String = "FICTIONAL RICE 1 KG") async throws -> ReceiptRecord {
        let fixture = SplitFixture.record(amounts: [amount, 100], adjustments: [(.discount, -10)])
        var fields = fixture.current.fields
        fields.merchant = merchant
        fields.items[0].sku = code
        fields.items[0].description = name
        fields.items[0].quantity = try ReceiptDecimal(coefficient: amount == 1000 ? 2 : 1, scale: 0)
        fields.items[0].unitPrice = ReceiptMoney(minorUnits: 500, currency: .cad)
        // Unique fictional bytes exercise asset identity without touching real photos.
        var image = try SyntheticFixture.imageData()
        image.append(marker)
        return try await store.create(extraction: fixture.original, originalImage: image,
                                      mediaType: "image/png", correction: fields, review: .sourceReviewed)
    }

    private func load(_ store: ReceiptStore, id: UUID) async throws -> ReceiptRecord {
        let record = try await store.receipt(id: id)
        return try XCTUnwrap(record)
    }

    private func save(_ store: ReceiptStore, _ a: ReceiptRecord, _ b: ReceiptRecord,
                      verdict: PurchaseLinkDecision.Verdict? = .sameProduct,
                      pack: PurchaseLinkDecision.Pack = .same,
                      permit: ReceiptOperationPermit? = nil) async throws -> [ReceiptRecord] {
        try await store.savePurchaseLink(
            first: PurchaseEvidence(record: a, lineID: a.current.fields.items[0].id),
            second: PurchaseEvidence(record: b, lineID: b.current.fields.items[0].id),
            expectedFirstLinks: a.purchaseLinks?.id, expectedSecondLinks: b.purchaseLinks?.id,
            verdict: verdict, pack: pack, permit: permit)
    }

    private func decision(_ pair: [ReceiptRecord]) -> PurchaseLinkDecision? {
        PurchaseLinkEngine.decision(pair[0], line: pair[0].current.fields.items[0].id,
                                    pair[1], line: pair[1].current.fields.items[0].id)
    }

    private func candidate(_ a: ReceiptRecord, _ b: ReceiptRecord) -> PurchaseLinkEngine.Reason? {
        PurchaseLinkEngine.candidate(a, line: a.current.fields.items[0].id,
                                     b, line: b.current.fields.items[0].id)
    }

    struct Pair {
        let scenario: String
        let left: String
        let right: String
        let codes: (String?, String?)
        let crossStore: Bool
        let same: Bool
        let expected: PurchaseLinkEngine.Reason?

        init(_ scenario: String, _ left: String, _ right: String,
             codes: (String?, String?) = (nil, nil), crossStore: Bool = false,
             same: Bool = true, expected: PurchaseLinkEngine.Reason? = nil) {
            self.scenario = scenario
            self.left = left
            self.right = right
            self.codes = codes
            self.crossStore = crossStore
            self.same = same
            self.expected = expected
        }
    }
    private var cases: [Pair] { [
        Pair("case and spaces", "Oak Oats 1kg", "OAK   OATS 1KG", expected: .sameStoreDescription),
        Pair("one code missing", "Elm Rice", "Elm Rice", codes: ("ER7", nil), expected: .sameStoreDescription),
        Pair("full width", "ＭＩＬＫ", "Milk", expected: .sameStoreDescription),
        Pair("stable code", "Pine MLK 2%", "Pine Milk 2%", codes: ("a1", "A1"), expected: .sameStoreCode),
        Pair("abbreviation", "Pine MLK 2%", "Pine Milk 2%"),
        Pair("translation", "枫叶豆乳", "Maple Soy Milk"),
        Pair("OCR", "Elm R1ce", "Elm Rice"),
        Pair("different stores", "Oak Oats 1kg", "Oak Oats 1kg", crossStore: true),
        Pair("local codes", "Elm Rice", "Elm Rice", codes: ("E7", "R3"), crossStore: true),
        Pair("changed code", "Elm Rice", "Elm Rice", codes: ("E7", "E8")),
        Pair("variable weight", "Gala Apples 0.74 kg", "Gala Apples 1.12 kg"),
        Pair("equivalent multipack", "Oak Tea 6x250mL", "Oak Tea 6 PK 250 ML"),
        Pair("fat variant", "Pine Milk 1%", "Pine Milk 2%", same: false),
        Pair("different multipack", "Tea 6x250mL", "Tea 12x250mL", same: false),
        Pair("code reused for size", "Elm Rice 1kg", "Elm Rice 2kg", codes: ("7", "7"),
             same: false, expected: .sameStoreCode),
        Pair("ambiguous label", "Tea", "Tea", codes: ("T1", "T2"), same: false),
        Pair("unrelated local code", "Rice", "Soap", codes: ("1", "1"), crossStore: true, same: false)
    ] }

    private func groupRecords(_ store: ReceiptStore) async throws -> [ReceiptRecord] {
        var records: [ReceiptRecord] = []
        for index in 0..<4 {
            let (image, original, draft) = SyntheticSearchPreview.fixture(index, organized: true)
            records.append(try await store.create(extraction: original, originalImage: image,
                mediaType: "image/png", correction: draft.fields, review: .sourceReviewed))
        }
        return records
    }

    private func groupRows(_ records: [ReceiptRecord], index: Int = 0) -> [PurchaseEvidence] {
        records.map { PurchaseEvidence(record: $0, lineID: $0.current.fields.items[index].id) }
    }

    func testConfirmedHistoryFromEveryGroupMemberAndManualSeparation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let records = try await groupRecords(store)
        let rows = groupRows(records)
        let group = PurchaseGroupChoice(id: UUID(), members: Array(rows.prefix(3)), verdict: .sameProduct)
        let lookup = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        let updated = try await store.applyPurchaseGroups(.init(choices: [group], records: lookup))
        let saved = try await store.receipts()
        for row in rows.prefix(3) {
            let source = try XCTUnwrap(updated[row.endpoint.receiptID])
            let current = PurchaseHistoryEntry(record: source, line: source.current.fields.items[0])
            let entries = PurchaseHistoryEntry.entries(for: row.endpoint, in: saved)
            let summary = PurchaseHistorySummary(current: current, entries: entries)
            XCTAssertEqual(summary.occasions, 3)
            XCTAssertEqual(summary.lastDate, records[0].current.fields.purchaseDate)
            XCTAssertEqual(summary.confirmed.union([row.endpoint]), Set(rows.prefix(3).map(\.endpoint)))
            XCTAssertTrue(summary.comparisons.isEmpty)
        }
        let changed = try await store.savePurchaseLink(first: rows[0], second: rows[1],
            expectedFirstLinks: updated[records[0].id]?.purchaseLinks?.id,
            expectedSecondLinks: updated[records[1].id]?.purchaseLinks?.id,
            verdict: .differentProduct, separateSecond: true)
        XCTAssertEqual(changed[1].purchaseLinks?.groups(for: rows[1]), [])
        XCTAssertEqual(changed[0].purchaseLinks?.groups(for: rows[0]), [group.id])
        let survivors = try await store.receipts()
        let entries = PurchaseHistoryEntry.entries(for: rows[0].endpoint, in: survivors)
        XCTAssertFalse(entries.contains { $0.id == rows[1].endpoint })
        XCTAssertTrue(entries.contains { $0.id == rows[2].endpoint })
        var edited = records[2].current.fields
        edited.items[0].description = "Corrected fictional product"
        _ = try await store.revise(id: records[2].id, expectedRevision: records[2].current.id, fields: edited)
        let revised = try await store.receipts()
        let refresh = PurchaseHistoryEntry.entries(for: rows[0].endpoint, in: revised)
        XCTAssertFalse(refresh.contains { $0.id == rows[2].endpoint })
        try await store.close()
    }

    func testHistorySummaryCountsReceiptsAndUsesOnlyVerifiedPrices() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let a = try await create(store, marker: 1)
        let b = try await create(store, marker: 2, amount: 1000)
        let c = try await create(store, marker: 3)
        let source = groupRows([a])[0]
        let evidence = PurchasePriceEvidence(firstBasis: .calculated, secondBasis: .printed,
                                             firstUnit: .each, secondUnit: .each, tax: .beforeTax)
        let saved = try await store.savePurchaseLink(first: source, second: groupRows([b])[0],
            expectedFirstLinks: nil, expectedSecondLinks: nil, verdict: .sameProduct, pack: .same,
            priceEvidence: evidence)
        let more = try await store.savePurchaseLink(first: source, second: groupRows([b], index: 1)[0],
            expectedFirstLinks: saved[0].purchaseLinks?.id, expectedSecondLinks: saved[1].purchaseLinks?.id,
            verdict: .sameProduct, pack: .different)
        let current = PurchaseHistoryEntry(record: more[0], line: more[0].current.fields.items[0])
        let entries = PurchaseHistoryEntry.entries(for: source.endpoint, in: more + [c])
        XCTAssertEqual(entries.count, 3)
        let summary = PurchaseHistorySummary(current: current, entries: entries)
        XCTAssertEqual(summary.confirmed.count, 2)
        XCTAssertEqual(summary.occasions, 2)
        XCTAssertEqual(summary.comparisons.count, 1)
        XCTAssertEqual(summary.comparisons.first?.prices.tax, .beforeTax)
        XCTAssertEqual(summary.comparisons.first?.prices.order, .orderedSame)
        try await store.close()
    }

    func testGroupReviewIsExplicitAndSplitsWithoutTransitiveLinks() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let records = try await groupRecords(store)
        let lookup = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        let rows = groupRows(records)
        let pairs = try PurchaseShortlist(records: records, eligible: rows).pairs
        let groups = PurchaseGroupDraft.proposals(pairs, records: lookup, local: .init(), cloud: .init())
        var first = try XCTUnwrap(groups.first)
        XCTAssertEqual(first.rows.count, 4)
        XCTAssertNil(first.choice)
        first.verdict = .sameProduct
        first.toggle(rows[2].endpoint)
        XCTAssertNil(first.choice)
        first.toggle(rows[3].endpoint)
        var second = try XCTUnwrap(first.split())
        XCTAssertNil(second.choice)
        first.verdict = .sameProduct
        second.verdict = .differentProduct
        let change = PurchaseGroupChange(choices: [try XCTUnwrap(first.choice), try XCTUnwrap(second.choice)], records: lookup)
        let after = try await store.applyPurchaseGroups(change)
        for i in 0...1 {
            let stored = try await load(store, id: records[i].id)
            XCTAssertEqual(stored.purchaseLinks?.groups(for: rows[i]), [first.id])
            XCTAssertEqual(stored.purchaseLinks?.decisions, [])
            XCTAssertEqual(stored.current, records[i].current)
        }
        XCTAssertEqual(after[records[2].id]?.purchaseLinks?.decisions.first?.verdict, .differentProduct)
        XCTAssertTrue(try PurchaseShortlist(records: records.prefix(2).compactMap { after[$0.id] },
                                            eligible: rows).pairs.isEmpty)
        let undo = try XCTUnwrap(change.undo(after: after))
        let restored = try await store.applyPurchaseGroups(undo)
        for record in restored.values {
            let links = try XCTUnwrap(record.purchaseLinks)
            XCTAssertTrue(links.activeIDs.isEmpty)
            XCTAssertEqual(links.undoOf, after[record.id]?.purchaseLinks?.id)
            XCTAssertEqual(links.retired, after[record.id]?.purchaseLinks?.activeIDs)
        }
        let chain = try (0...1).map { index in
            try XCTUnwrap(PurchaseShortlist(records: Array(records[index...index+1]), eligible: rows).pairs.first)
        }
        let direct = PurchaseGroupDraft.proposals(chain, records: lookup, local: .init(), cloud: .init())
        XCTAssertEqual(direct.map { $0.rows.count }, [2])
        try await store.close()
    }

    func testGroupRejectsExclusionDeletionAndStaleUndo() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let records = try await groupRecords(store)
        let lookup = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        let group = PurchaseGroupChoice(id: UUID(), members: groupRows(records), verdict: .sameProduct)
        let change = PurchaseGroupChange(choices: [group], records: lookup)
        let after = try await store.applyPurchaseGroups(change)
        let undo = try XCTUnwrap(change.undo(after: after))
        let a = try XCTUnwrap(after[records[0].id]), b = try XCTUnwrap(after[records[1].id])
        do { _ = try await save(store, a, b, verdict: .differentProduct); XCTFail() }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .editConflict) }
        _ = try await save(store, a, b)
        do { _ = try await store.applyPurchaseGroups(undo); XCTFail() }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .editConflict) }
        let preserved = try await load(store, id: a.id)
        XCTAssertEqual(preserved.purchaseLinks?.decisions.count, 1)
        let other = PurchaseGroupChoice(id: UUID(), members: groupRows(records, index: 1), verdict: .sameProduct)
        var latest = after
        latest[a.id] = preserved
        latest[b.id] = try await load(store, id: b.id)
        let pending = PurchaseGroupChange(choices: [other], records: latest)
        var edited = a.current.fields
        edited.items[1].description = "Fictional change"
        _ = try await store.revise(id: a.id, expectedRevision: a.current.id, fields: edited)
        do { _ = try await store.applyPurchaseGroups(pending); XCTFail() }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .editConflict) }
        try await store.delete(id: b.id)
        do { _ = try await store.applyPurchaseGroups(pending); XCTFail() }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .notFound) }
        try await store.close()
    }

    func testGroupBatchRollsBackAndRejectsConflictingMembers() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let records = try await groupRecords(store)
        let blocked = try await save(store, records[1], records[2], verdict: .differentProduct)
        let current = [records[0]] + blocked + [records[3]]
        let lookup = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
        let conflict = PurchaseGroupChoice(id: UUID(), members: groupRows(current), verdict: .sameProduct)
        XCTAssertThrowsError(try PurchaseGroupChange(choices: [conflict], records: lookup).updated(lookup))
        let group = PurchaseGroupChoice(id: UUID(), members: groupRows(current, index: 1), verdict: .sameProduct)
        let change = PurchaseGroupChange(choices: [group], records: lookup)
        try await store.close()
        let faulty = try ReceiptStore(directory: directory, keyProvider: Key(), fault: { point in
            if point == .afterReceiptWrite { throw ReceiptStoreError.injectedFailure }
        })
        do { _ = try await faulty.applyPurchaseGroups(change); XCTFail() }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .injectedFailure) }
        for record in current {
            let reloaded = try await load(faulty, id: record.id)
            XCTAssertEqual(reloaded.purchaseLinks, record.purchaseLinks)
        }
        try await faulty.close()
    }

    func testMatchRequestsAndResponseBoundary() throws {
        let item = PurchaseMatchBatch.Item(name: "Fictional oats", code: "ABC", unit: "kg", store: "A")
        let pair = PurchaseMatchBatch.Pair(left: item, right: item)
        let batch = PurchaseMatchBatch(pairs: [pair])
        for model in ReceiptAIModel.presets {
            let endpoint = model == .custom ? ReceiptCustomEndpoint(address: "https://example.org", model: "demo") : nil
            let key = ReceiptAICredential(id: UUID(), key: "fictionalKey", endpoint: endpoint)
            let request = try batch.request(model: model, credential: key)
            let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
            XCTAssertTrue(body.contains(item.name))
            for field in ["image_url", "inlineData", "base64", "fictionalKey", "receiptID", "amount", "assetHash"] {
                XCTAssertFalse(body.contains(field), field)
            }
        }
        XCTAssertEqual(try batch.decode(Data(#"{"matches":[1]}"#.utf8)), [0])
        for value in ["0", "1,1", "2", "-1", "true", "\"1\""] {
            XCTAssertThrowsError(try batch.decode(Data("{\"matches\":[\(value)]}".utf8)))
        }
        XCTAssertThrowsError(try batch.decode(Data(#"{"matches":[],"amount":1}"#.utf8)))
        XCTAssertThrowsError(try PurchaseMatchBatch(pairs: Array(repeating: pair, count: 7)).prompt())
        let sensitive = PurchaseMatchBatch.Item(name: "Member 123", code: nil, unit: nil, store: "A")
        XCTAssertFalse(PurchaseMatchBatch.Pair(left: sensitive, right: item).safeForUpload)
    }

    func testMatchRetryReusesOnlyCompleteChecks() async throws {
        let pairs = (0..<7).map { i in
            let item = PurchaseMatchBatch.Item(name: "Item \(i)", code: nil, unit: nil, store: "A")
            return PurchaseMatchBatch.Pair(left: item, right: item)
        }
        var progress = PurchaseMatchProgress()
        let first = PurchaseMatchBatch(pairs: Array(pairs.prefix(6)))
        XCTAssertThrowsError(try progress.accept([6], for: first))
        XCTAssertTrue(progress.decisions.isEmpty)
        try progress.accept([1], for: first)
        XCTAssertEqual(progress.remaining(pairs + pairs), [pairs[6]])
        let task = Task {
            var copy = progress
            withUnsafeCurrentTask { $0?.cancel() }
            XCTAssertThrowsError(try copy.accept([0], for: .init(pairs: [pairs[6]])))
            XCTAssertEqual(copy.decisions, progress.decisions)
        }
        try await task.value
    }

    // Reproducible P38-11 simulator workload. Fixture creation and image I/O are outside the timer.
    func testLocalOrganizationAcceptanceAcrossRanges() async throws {
        let today = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-10T12:00:00Z"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func receipt(day: Int, marker: UInt8, store: String, name: String? = nil, code: String? = nil) throws -> ReceiptRecord {
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: -day, to: today))
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            let printed = try ReceiptDate(year: XCTUnwrap(parts.year), month: XCTUnwrap(parts.month), day: XCTUnwrap(parts.day))
            let original = SearchFixture.extraction(merchant: store, date: printed)
            var fields = original.fields
            if let name {
                fields.items = [fields.items[0]]
                fields.items[0].description = name
                fields.items[0].sku = code
                fields.total = fields.items[0].amount
            }
            return ReceiptRecord(id: UUID(), createdAt: date, updatedAt: date, original: original,
                asset: .init(id: UUID(), mediaType: "image/png", byteCount: 1, sha256: Data(repeating: marker, count: 32)),
                revisions: [.init(id: UUID(), createdAt: date, fields: fields, review: .sourceReviewed)])
        }
        func residentKiB() throws -> UInt64 {
            var info = mach_task_basic_info()
            var size = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                    task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &size)
                }
            }
            guard result == KERN_SUCCESS else { throw NSError(domain: NSMachErrorDomain, code: Int(result)) }
            return UInt64(info.resident_size) / 1024
        }
        let records = try (0..<190).map { try receipt(day: $0, marker: UInt8($0), store: "Fictional \($0 % 3)") }
        let lookup = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        for (period, days) in [(PurchaseOrganizationPreview.Period.week, 7), (.month, 30), (.halfYear, 183)] {
            let window = PurchaseOrganizationPreview.Window(period, now: today, timeZone: .gmt)
            var hits = 0, misses = 0, falseHits = 0
            for fixture in cases {
                let left = try receipt(day: 0, marker: 0, store: "A", name: fixture.left, code: fixture.codes.0)
                let right = try receipt(day: days - 1, marker: 1, store: fixture.crossStore ? "B" : "A",
                                        name: fixture.right, code: fixture.codes.1)
                let input = [left, right]
                let preview = PurchaseOrganizationPreview(records: input, window: window, includeUndated: false)
                XCTAssertEqual(preview.eligibleReceipts, 2)
                let pairs = try PurchaseShortlist(records: input, eligible: preview.lines).pairs
                let proposals = PurchaseGroupDraft.proposals(pairs, records: [left.id: left, right.id: right],
                                                            local: .init(), cloud: .init())
                XCTAssertTrue(proposals.compactMap(\.choice).isEmpty)
                if fixture.same {
                    if proposals.isEmpty { misses += 1 } else { hits += 1 }
                } else if !proposals.isEmpty { falseHits += 1 }
            }
            XCTAssertEqual([hits, misses, falseHits], [11, 1, 0])
            let preview = PurchaseOrganizationPreview(records: records, window: window, includeUndated: false)
            XCTAssertEqual(preview.eligibleReceipts, days)
            let run = PurchaseMatchingRun()
            run.find(records: records, eligible: preview.lines)
            run.cancel()
            await Task.yield()
            XCTAssertFalse(run.busy)
            XCTAssertNil(run.candidates)
            let worker = Task.detached {
                withUnsafeCurrentTask { $0?.cancel() }
                return try PurchaseShortlist(records: records, eligible: preview.lines)
            }
            do { _ = try await worker.value; XCTFail("Cancelled work was published") }
            catch is CancellationError {}
            var samples = [Int](), rss = [UInt64](), growth = [UInt64]()
            for _ in 0..<3 {
                let initial = try residentKiB()
                var peak = initial
                let start = ProcessInfo.processInfo.systemUptime
                let slice = PurchaseOrganizationPreview(records: records, window: window, includeUndated: false)
                run.find(records: records, eligible: slice.lines)
                while run.busy {
                    guard ProcessInfo.processInfo.systemUptime - start < 10 else { run.cancel(); return XCTFail("Timed out") }
                    peak = max(peak, try residentKiB())
                    try await Task.sleep(for: .milliseconds(1))
                }
                let pairs = try XCTUnwrap(run.candidates)
                let proposals = PurchaseGroupDraft.proposals(pairs, records: lookup, local: .init(), cloud: .init())
                samples.append(Int((ProcessInfo.processInfo.systemUptime - start) * 1000))
                peak = max(peak, try residentKiB())
                rss.append(peak)
                growth.append(peak - initial)
                XCTAssertEqual(proposals.count, 3)
                XCTAssertTrue(proposals.allSatisfy { $0.rows.count == days && $0.choice == nil })
                XCTAssertEqual(Set(proposals.flatMap { $0.rows.map(\.id) }).count, days * 3)
                XCTAssertTrue(run.local.decisions.isEmpty && run.remote.decisions.isEmpty)
            }
            XCTAssertTrue(records.allSatisfy { $0.purchaseLinks == nil && $0.original.fields == $0.current.fields })
            print("P38-11 days=\(days) hits=\(hits) misses=\(misses) false=\(falseHits) ms=\(samples) processKiB=\(rss) growthKiB=\(growth)")
        }
    }

    func testOrganizationModelProbe() async throws {
        guard ProcessInfo.processInfo.environment["SLIPLET_MATCH_PROBE"] == "1" else {
            throw XCTSkip("Opt-in fictional Foundation Models comparison")
        }
        var hits = 0, falseHits = 0
        let start = Date()
        for offset in stride(from: 0, to: cases.count, by: PurchaseMatchBatch.limit) {
            let group = Array(cases.dropFirst(offset).prefix(PurchaseMatchBatch.limit))
            let batch = PurchaseMatchBatch(pairs: group.map {
                .init(left: .init(name: $0.left, code: $0.codes.0, unit: nil, store: "A"),
                      right: .init(name: $0.right, code: $0.codes.1, unit: nil, store: $0.crossStore ? "B" : "A"))
            })
            let ids = try await batch.localModel()
            for index in ids {
                if group[index].same { hits += 1 } else { falseHits += 1 }
            }
        }
        print("P38-07 AFM pairs=\(cases.count) TP=\(hits) FP=\(falseHits) seconds=\(Date().timeIntervalSince(start))")
    }

    func testOrganizationShortlistAgainstHistoryBaseline() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        var hits = 0, falseHits = 0
        for (index, fixture) in cases.enumerated() {
            let a = try await create(store, marker: UInt8(2 * index), code: fixture.codes.0, name: fixture.left)
            let b = try await create(store, marker: UInt8(2 * index + 1),
                                     merchant: fixture.crossStore ? "OTHER STORE" : "FICTIONAL STORE",
                                     code: fixture.codes.1, name: fixture.right)
            let allowed = [a, b].map { PurchaseEvidence(record: $0, lineID: $0.current.fields.items[0].id) }
            let matches = try PurchaseShortlist(records: [a, b], eligible: allowed).pairs
            XCTAssertLessThanOrEqual(matches.count, 1)
            if !matches.isEmpty {
                if fixture.same { hits += 1 } else { falseHits += 1 }
            }
            XCTAssertEqual(!matches.isEmpty, fixture.same && fixture.scenario != "translation", fixture.scenario)
            let excluded = try await save(store, a, b, verdict: .differentProduct, pack: .unknown)
            XCTAssertTrue(try PurchaseShortlist(records: excluded, eligible: allowed).pairs.isEmpty)
            XCTAssertTrue(try PurchaseShortlist(records: [a, excluded[1]], eligible: allowed).pairs.isEmpty)
        }
        print("P38-07 local pairs=\(cases.count) TP=\(hits) FP=\(falseHits)")
        try await store.close()
    }

    // Freeze discovery separately from identity. Each case is an independent pair
    // of fictional purchases. A shared code is not ground truth for a shared pack.
    func testHistoryDiscoveryBaseline() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        var hits = 0, misses = 0, falseHits = 0, excluded = 0, confirmed = 0
        for (index, fixture) in cases.enumerated() {
            let a = try await create(store, marker: UInt8(2 * index), code: fixture.codes.0, name: fixture.left)
            let b = try await create(store, marker: UInt8(2 * index + 1),
                                     merchant: fixture.crossStore ? "OTHER STORE" : "FICTIONAL STORE",
                                     code: fixture.codes.1, name: fixture.right)
            let origin = PurchaseEndpoint(receiptID: a.id, lineID: a.current.fields.items[0].id)
            let peer = PurchaseEndpoint(receiptID: b.id, lineID: b.current.fields.items[0].id)
            let reason = candidate(a, b)
            XCTAssertEqual(reason, fixture.expected, fixture.scenario)
            XCTAssertEqual(candidate(b, a), reason, fixture.scenario)
            XCTAssertNil(decision([a, b]), fixture.scenario)
            let visible = PurchaseHistoryEntry.entries(for: origin, in: [a, b]).contains { $0.id == peer }
            XCTAssertEqual(visible, reason != nil, fixture.scenario)
            switch (fixture.same, visible) {
            case (true, true): hits += 1
            case (true, false): misses += 1
            case (false, true): falseHits += 1
            case (false, false): excluded += 1
            }

            // Simulate an explicit decision, including pairs discovery cannot find.
            let verdict: PurchaseLinkDecision.Verdict = fixture.same ? .sameProduct : .differentProduct
            let pair = try await save(store, a, b, verdict: verdict, pack: .unknown)
            XCTAssertNil(candidate(pair[0], pair[1]), fixture.scenario)
            XCTAssertEqual(decision(pair)?.verdict, verdict, fixture.scenario)
            XCTAssertNil(decision(pair)?.priceEvidence)
            let linked = PurchaseHistoryEntry.entries(for: origin, in: pair).contains { $0.id == peer }
            XCTAssertEqual(linked, fixture.same, fixture.scenario)
            XCTAssertEqual(PurchaseHistoryEntry.entries(for: peer, in: pair).contains { $0.id == origin },
                           fixture.same, fixture.scenario)
            if linked { confirmed += 1 }
        }
        print("P38-05 pairs=\(cases.count) TP=\(hits) FN=\(misses) FP=\(falseHits) TN=\(excluded) explicitSameVisible=\(confirmed)")
        try await store.close()
    }

    func testHistoryRejectsDuplicateScansAndStaleManualEvidence() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let a = try await create(store, marker: 1)
        let origin = PurchaseEndpoint(receiptID: a.id, lineID: a.current.fields.items[0].id)
        let duplicate = try await create(store, marker: 1)
        let refund = try await create(store, marker: 2, amount: -500)
        for invalid in [duplicate, refund] {
            XCTAssertTrue(PurchaseHistoryEntry.entries(for: origin, in: [a, invalid]).isEmpty)
            do {
                _ = try await save(store, a, invalid)
                XCTFail("Ineligible purchase was linked")
            } catch ReceiptValidationError.invalidEvidence {}
        }

        let b = try await create(store, marker: 3, merchant: "OTHER STORE")
        let pair = try await save(store, a, b, pack: .unknown)
        XCTAssertTrue(PurchaseHistoryEntry.entries(for: origin, in: [pair[0], b]).isEmpty)
        var fields = b.current.fields
        fields.items[0].description = "Different purchase"
        let edited = try await store.revise(id: b.id, expectedRevision: b.current.id, fields: fields)
        XCTAssertNil(decision([pair[0], edited]))
        XCTAssertTrue(PurchaseHistoryEntry.entries(for: origin, in: [pair[0], edited]).isEmpty)

        let c = try await create(store, marker: 4)
        let rejected = try await save(store, pair[0], c, verdict: .differentProduct, pack: .unknown)
        var corrected = c.current.fields
        corrected.purchaseDate = nil
        let changed = try await store.revise(id: c.id, expectedRevision: c.current.id, fields: corrected)
        XCTAssertNil(decision([rejected[0], changed]))
        XCTAssertNotNil(candidate(rejected[0], changed), "The raw matcher sees a matching code again")
        XCTAssertTrue(PurchaseHistoryEntry.entries(for: origin, in: [rejected[0], changed]).isEmpty,
                      "History must still honor an explicit exclusion after a revision")
        try await store.close()
    }

    func testDiscoveryNeverConfirmsIdentityOrEquatesAmounts() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let a = try await create(store, marker: 1)
        let b = try await create(store, marker: 2, amount: 1000)
        XCTAssertEqual(candidate(a, b), .sameStoreCode)
        XCTAssertNil(decision([a, b]))
        let pair = try await save(store, a, b)
        XCTAssertEqual(decision(pair)?.verdict, .sameProduct)
        XCTAssertEqual(pair[0].current.fields.items[0].unitPrice, pair[1].current.fields.items[0].unitPrice)
        XCTAssertNotEqual(pair[0].current.fields.items[0].amount, pair[1].current.fields.items[0].amount)
        XCTAssertEqual(pair[0].revisions, a.revisions)

        let otherStore = try await create(store, marker: 3, merchant: "OTHER STORE")
        XCTAssertNil(candidate(a, otherStore))
        let duplicate = try await create(store, marker: 1)
        XCTAssertNil(candidate(a, duplicate))
        let refund = try await create(store, marker: 4, amount: -500)
        XCTAssertNil(candidate(a, refund))
        let missingCode = try await create(store, marker: 5, code: nil)
        XCTAssertEqual(candidate(a, missingCode), .sameStoreDescription)
        let conflict = try await create(store, marker: 6, code: "456")
        XCTAssertNil(candidate(a, conflict))
        let changedPack = try await create(store, marker: 7, name: "FICTIONAL RICE 2 KG")
        XCTAssertEqual(candidate(a, changedPack), .sameStoreCode)
        XCTAssertNil(decision([a, changedPack]))
        let sameReceipt = PurchaseLinkEngine.candidate(a, line: a.current.fields.items[0].id,
                                                       a, line: a.current.fields.items[1].id)
        XCTAssertNil(sameReceipt)
        let adjustment = PurchaseLinkEngine.candidate(a, line: a.current.fields.adjustments[0].id,
                                                      b, line: b.current.fields.items[0].id)
        XCTAssertNil(adjustment)
        try await store.close()
    }

    func testEncryptedRestartUndoRejectionAndStaleWrites() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let a = try await create(store, marker: 1), b = try await create(store, marker: 2)
        XCTAssertNil(a.purchaseLinks)
        let pair = try await save(store, a, b)
        do { _ = try await save(store, a, b); XCTFail("Stale write succeeded") }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .editConflict) }
        try await store.close()
        let bytes = try Data(contentsOf: directory.appendingPathComponent("receipts.sqlite"))
        XCTAssertNil(bytes.range(of: Data("purchaseLinks".utf8)))
        XCTAssertNil(bytes.range(of: Data("sameProduct".utf8)))
        let reopened = try ReceiptStore(directory: directory, keyProvider: Key())
        let loadedA = try await load(reopened, id: a.id)
        let loadedB = try await load(reopened, id: b.id)
        XCTAssertEqual(decision([loadedA, loadedB]), decision(pair))
        let removed = try await save(reopened, loadedA, loadedB, verdict: nil)
        XCTAssertNil(decision(removed))
        XCTAssertNil(decision([removed[0], pair[1]]), "One old peer must not resurrect an undone link")
        let rejected = try await save(reopened, removed[0], removed[1], verdict: .differentProduct, pack: .different)
        XCTAssertEqual(decision(rejected)?.verdict, .differentProduct)
        XCTAssertNil(candidate(rejected[0], rejected[1]))
        let undone = try await save(reopened, rejected[0], rejected[1], verdict: nil)
        XCTAssertEqual(candidate(undone[0], undone[1]), .sameStoreCode)
        try await reopened.close()
    }

    func testRevisionChangeAndRemovedLineInvalidateAndCanBeUnlinked() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let a = try await create(store, marker: 1), b = try await create(store, marker: 2)
        let pair = try await save(store, a, b)
        var fields = a.current.fields
        fields.items.removeFirst()
        let edited = try await store.revise(id: a.id, expectedRevision: a.current.id, fields: fields)
        XCTAssertNil(PurchaseLinkEngine.decision(edited, line: a.current.fields.items[0].id,
                                                 pair[1], line: b.current.fields.items[0].id))
        let cleared = try await store.savePurchaseLink(
            first: PurchaseEvidence(record: edited, lineID: a.current.fields.items[0].id),
            second: PurchaseEvidence(record: pair[1], lineID: b.current.fields.items[0].id),
            expectedFirstLinks: edited.purchaseLinks?.id, expectedSecondLinks: pair[1].purchaseLinks?.id,
            verdict: nil)
        XCTAssertTrue(cleared.allSatisfy { $0.purchaseLinks?.decisions.isEmpty == true })
        try await store.close()
    }

    func testPairWriteRollsBackAndRevokedWriteDoesNotCommit() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let a = try await create(store, marker: 1), b = try await create(store, marker: 2)
        let permit = ReceiptOperationPermit()
        permit.revoke()
        do { _ = try await save(store, a, b, permit: permit); XCTFail("Revoked write succeeded") }
        catch { XCTAssertTrue(error is CancellationError) }
        try await store.close()
        let faulty = try ReceiptStore(directory: directory, keyProvider: Key(), fault: { point in
            if point == .afterReceiptWrite { throw ReceiptStoreError.injectedFailure }
        })
        do { _ = try await save(faulty, a, b); XCTFail("Partial write committed") }
        catch { XCTAssertEqual(error as? ReceiptStoreError, .injectedFailure) }
        let unchangedA = try await faulty.receipt(id: a.id)
        let unchangedB = try await faulty.receipt(id: b.id)
        XCTAssertEqual(unchangedA, a); XCTAssertEqual(unchangedB, b)
        try await faulty.close()
    }

    func testLinksStayScopedToExplicitRowsAndDoNotBecomeTransitive() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let a = try await create(store, marker: 1)
        let b = try await create(store, marker: 2)
        let c = try await create(store, marker: 3)
        let ab = try await save(store, a, b)
        let bc = try await save(store, ab[1], c, pack: .unknown)
        XCTAssertEqual(decision([ab[0], bc[0]])?.verdict, .sameProduct)
        XCTAssertEqual(decision(bc)?.pack, .unknown)
        XCTAssertNil(decision([ab[0], bc[1]]))
        XCTAssertNil(PurchaseLinkEngine.decision(ab[0], line: a.current.fields.items[1].id,
                                                 bc[0], line: b.current.fields.items[0].id))
        let starred = try await store.organize(id: a.id, expectedRevision: a.current.id, action: .star)
        XCTAssertEqual(decision([starred, bc[0]])?.verdict, .sameProduct)
        try await store.delete(id: b.id)
        let missing = try await store.receipt(id: b.id)
        XCTAssertNil(missing)
        // Malformed mirrored data cannot be accepted through backup decoding.
        var malformed = starred
        let duplicateDecision = try XCTUnwrap(malformed.purchaseLinks?.decisions.first)
        malformed.purchaseLinks?.decisions.append(duplicateDecision)
        XCTAssertThrowsError(try malformed.validate())
        try await store.close()
    }

    func testLegacyRecordDecodesAndCannotLinkInvalidEndpoints() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let a = try await create(store, marker: 1)
        let duplicate = try await create(store, marker: 1)
        let refund = try await create(store, marker: 3, amount: -100)
        let bytes = try JSONEncoder().encode(a)
        let legacy = try JSONDecoder().decode(ReceiptRecord.self, from: bytes)
        XCTAssertNil(legacy.purchaseLinks)
        for invalid in [a, duplicate, refund] {
            do { _ = try await save(store, a, invalid); XCTFail("Invalid pair saved") }
            catch { XCTAssertEqual(error as? ReceiptValidationError, .invalidEvidence) }
        }
        try await store.close()
    }

    func testAutomaticHistoryIncludesArchivedAndEditedMatchesButExcludesRejectedPurchases() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let a = try await create(store, marker: 1)
        let b = try await create(store, marker: 2)
        let c = try await create(store, marker: 3)
        let endpoint = PurchaseEndpoint(receiptID: a.id, lineID: a.current.fields.items[0].id)
        let unlinked = PurchaseHistoryEntry.entries(for: endpoint, in: [a, b, c])
        XCTAssertEqual(Set(unlinked.map(\.record.id)), Set([b.id, c.id]))
        let ab = try await save(store, a, b)
        let ac = try await save(store, ab[0], c, verdict: .differentProduct)
        let archived = try await store.organize(id: b.id, expectedRevision: b.current.id, action: .archive)
        let initial = PurchaseHistoryEntry.entries(for: endpoint, in: [ac[0], archived, ac[1]])
        XCTAssertEqual(initial.map(\.record.id), [b.id])
        XCTAssertTrue(initial.first?.record.isArchived == true)
        var fields = b.current.fields
        fields.purchaseDate = nil
        let edited = try await store.revise(id: b.id, expectedRevision: b.current.id, fields: fields)
        let changed = PurchaseHistoryEntry.entries(for: endpoint, in: [ac[0], edited, ac[1]])
        XCTAssertEqual(changed.last?.record.id, b.id)
        XCTAssertEqual(changed.last?.record.current.review, .draft)
        try await store.delete(id: b.id)
        let surviving = try await store.receipts()
        XCTAssertFalse(PurchaseHistoryEntry.entries(for: endpoint, in: surviving).contains { $0.record.id == b.id })
        try await store.close()
    }

    func testWorkspacePublishesPairTogetherAndRejectsLockedAccess() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let a = try await create(store, marker: 1)
        let b = try await create(store, marker: 2, merchant: "OTHER STORE", code: "OTHER-1")
        XCTAssertNil(candidate(a, b))
        try await store.close()
        let workspace = ReceiptWorkspace(directory: directory, keyProvider: Key())
        workspace.activate(protectedDataAvailable: true)
        for _ in 0..<200 {
            if workspace.availability == .ready { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(workspace.availability, .ready)
        try await workspace.savePurchaseDecision(first: a, line: a.current.fields.items[0].id,
                                                  second: b, line: b.current.fields.items[0].id,
                                                  verdict: .sameProduct, pack: .same)
        let left = try XCTUnwrap(workspace.receipts.first { $0.id == a.id })
        let right = try XCTUnwrap(workspace.receipts.first { $0.id == b.id })
        XCTAssertEqual(decision([left, right])?.verdict, .sameProduct)
        XCTAssertFalse(workspace.saving)
        workspace.suspend()
        XCTAssertTrue(workspace.receipts.isEmpty)
        do { _ = try await workspace.purchaseOriginal(id: a.id); XCTFail("Locked original exposed") }
        catch { XCTAssertTrue(error is CancellationError) }
        do {
            try await workspace.savePurchaseDecision(first: left, line: a.current.fields.items[0].id,
                                                      second: right, line: b.current.fields.items[0].id,
                                                      verdict: nil, pack: .unknown)
            XCTFail("Locked change committed")
        } catch { XCTAssertTrue(error is CancellationError) }
    }

    func testPriceVerificationPersistsReversesAndClears() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ReceiptStore(directory: directory, keyProvider: Key())
        let a = try await create(store, marker: 1)
        let b = try await create(store, marker: 2, amount: 1000)
        let evidence = PurchasePriceEvidence(firstBasis: .calculated, secondBasis: .printed,
                                             firstUnit: .each, secondUnit: .each, tax: .beforeTax)
        let pair = try await store.savePurchaseLink(
            first: PurchaseEvidence(record: a, lineID: a.current.fields.items[0].id),
            second: PurchaseEvidence(record: b, lineID: b.current.fields.items[0].id),
            expectedFirstLinks: nil, expectedSecondLinks: nil, verdict: .sameProduct, pack: .same,
            priceEvidence: evidence)
        XCTAssertEqual(decision(pair)?.priceEvidence, evidence)
        try await store.close()
        let reopened = try ReceiptStore(directory: directory, keyProvider: Key())
        let left = try await load(reopened, id: a.id), right = try await load(reopened, id: b.id)
        let saved = try XCTUnwrap(decision([left, right])?.priceEvidence)
        XCTAssertEqual(saved, evidence)
        let result = try PurchasePriceComparison.compare(right, line: b.current.fields.items[0].id,
                                                         left, line: a.current.fields.items[0].id,
                                                         evidence: saved.reversed)
        XCTAssertEqual(result.order, .orderedSame)
        let cleared = try await save(reopened, left, right)
        XCTAssertNil(decision(cleared)?.priceEvidence)
        XCTAssertEqual(decision(cleared)?.verdict, .sameProduct)
        try await reopened.close()
    }

    func testBackupRestoresPairButCannotOverwriteUndoFromOldPeer() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try ReceiptStore(directory: directory.appendingPathComponent("source"), keyProvider: Key())
        let a = try await create(source, marker: 1), b = try await create(source, marker: 2)
        let pair = try await save(source, a, b)
        let archive = directory.appendingPathComponent("fictional.slipletbackup")
        try await source.exportBackup(to: archive, password: "fictional password", permit: ReceiptOperationPermit())
        let prepared = try await ReceiptBackupPreparation.prepare(url: archive, password: "fictional password", permit: ReceiptOperationPermit())
        let target = try ReceiptStore(directory: directory.appendingPathComponent("target"), keyProvider: Key())
        let preview = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        _ = try await target.mergeBackup(prepared, expected: preview, permit: ReceiptOperationPermit())
        let restoredA = try await load(target, id: a.id)
        let restoredB = try await load(target, id: b.id)
        XCTAssertEqual(decision([restoredA, restoredB]), decision(pair))
        let cleared = try await save(target, restoredA, restoredB, verdict: nil)
        try await target.delete(id: b.id)
        let again = try await target.previewBackup(prepared, permit: ReceiptOperationPermit())
        _ = try await target.mergeBackup(prepared, expected: again, permit: ReceiptOperationPermit())
        let oldPeer = try await load(target, id: b.id)
        XCTAssertNil(decision([cleared[0], oldPeer]))
        try await source.close(); try await target.close()
    }
}
