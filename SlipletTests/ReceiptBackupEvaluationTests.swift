#if targetEnvironment(simulator) && DEBUG
import CryptoKit
import Synchronization
import FoundationModels
import XCTest
@testable import Sliplet

/// Development data only. Never emit per-purchase details or pass corrections to the reader.
@MainActor final class ReceiptBackupEvaluationTests: XCTestCase {
    private struct Score: Encodable {
        var attempted = 0, failures = 0, intelligenceSelections = 0
        var merchants = 0, correctMerchants = 0, dates = 0, correctDates = 0
        var totals = 0, correctTotals = 0, expectedItems = 0, predictedItems = 0, correctItems = 0

        var suggestedMerchants = 0, exactSuggestions = 0, compactSuggestions = 0

        mutating func checkSuggestion(_ heading: ReceiptOCRLine?, against merchant: String?) {
            guard let heading, let merchant, !normalize(merchant).isEmpty else { return }
            suggestedMerchants += 1
            if normalize(heading.text) == normalize(merchant) { exactSuggestions += 1 }
            if !compact(merchant).isEmpty && compact(heading.text) == compact(merchant) { compactSuggestions += 1 }
        }

        var events: [String: Int] = [:]
        var missingMerchant = 0, missingDate = 0, missingTotal = 0
        var merchantMissInRows = 0, merchantMissInHeadings = 0, dateMissInCandidates = 0
        var totalMissInTokens = 0, totalMissOnTotalRow = 0
        var itemAmountHits = 0, itemNameHits = 0, itemMissSameRow = 0
        var itemMissBothSeparate = 0, itemMissOnlyPrice = 0, itemMissOnlyName = 0, itemMissNeither = 0

        private func compact(_ text: String) -> String {
            text.uppercased().filter { $0.isLetter || $0.isNumber }
        }

        private func normalize(_ text: String?) -> String {
            (text ?? "").uppercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }

        mutating func add(_ predicted: ReceiptFields?, against expected: ReceiptFields, lines: [ReceiptOCRLine] = []) {
            let rows = ReceiptParser.rows(lines).map { $0.text }
            let names = rows.map(compact)
            let prices = rows.map { text in
                ReceiptParser.monetaryTokens(text).compactMap { token -> Int64? in
                    guard let range = Range(token.range, in: text) else { return nil }
                    return ReceiptParser.printedMoney(String(text[range]))
                }
            }
            if let merchant = expected.merchant, normalize(merchant) != normalize(predicted?.merchant),
               !compact(merchant).isEmpty {
                if normalize(predicted?.merchant).isEmpty { missingMerchant += 1 }
                if names.contains(where: { $0.contains(compact(merchant)) }) { merchantMissInRows += 1 }
                if ReceiptParser.merchantHeadingCandidates(from: lines).contains(where: {
                    compact($0.text).contains(compact(merchant))
                }) { merchantMissInHeadings += 1 }
            }
            if let date = expected.purchaseDate, date != predicted?.purchaseDate {
                if predicted?.purchaseDate == nil { missingDate += 1 }
                if rows.contains(where: { text in
                    ReceiptParser.dateCandidates(text).contains { $0.0 == date }
                }) { dateMissInCandidates += 1 }
            }
            if let total = expected.total, total != predicted?.total {
                if predicted?.total == nil { missingTotal += 1 }
                if total.currency.minorUnitScale == 2 {
                    let hits = rows.indices.filter { prices[$0].contains(total.minorUnits) }
                    if !hits.isEmpty { totalMissInTokens += 1 }
                    if hits.contains(where: { ReceiptParser.summaryLabel(rows[$0])?.kind == .total }) {
                        totalMissOnTotalRow += 1
                    }
                }
            }
            // Unordered one-to-one checks distinguish missing amounts from naming differences.
            var amounts = predicted?.items.compactMap { $0.amount } ?? []
            var labels = predicted?.items.map { normalize($0.paperName) } ?? []
            for item in expected.items {
                if let amount = item.amount, let i = amounts.firstIndex(of: amount) {
                    amounts.remove(at: i)
                    itemAmountHits += 1
                }
                if !normalize(item.description).isEmpty, let i = labels.firstIndex(of: normalize(item.paperName)) {
                    labels.remove(at: i)
                    itemNameHits += 1
                }
            }
            attempted += 1
            if predicted == nil { failures += 1 }
            if !normalize(expected.merchant).isEmpty {
                merchants += 1
                if normalize(predicted?.merchant) == normalize(expected.merchant) { correctMerchants += 1 }
            }
            if let date = expected.purchaseDate {
                dates += 1
                if date == predicted?.purchaseDate { correctDates += 1 }
            }
            if let total = expected.total {
                totals += 1
                if total == predicted?.total { correctTotals += 1 }
            }
            var remaining = predicted?.items ?? []
            predictedItems += remaining.count
            expectedItems += expected.items.count
            for item in expected.items {
                guard let amount = item.amount, !normalize(item.description).isEmpty,
                      let index = remaining.firstIndex(where: {
                          $0.amount == amount && normalize($0.paperName) == normalize(item.paperName)
                      }) else {
                    // Evidence presence is a hint only. A repeated price can belong to a different row.
                    let name = compact(item.paperName)
                    let n = Set(rows.indices.filter { !name.isEmpty && names[$0].contains(name) })
                    let m = Set(rows.indices.filter { i in
                        guard let amount = item.amount, amount.currency.minorUnitScale == 2 else { return false }
                        return prices[i].contains(amount.minorUnits)
                    })
                    if !n.isDisjoint(with: m) { itemMissSameRow += 1 }
                    else if !n.isEmpty && !m.isEmpty { itemMissBothSeparate += 1 }
                    else if !m.isEmpty { itemMissOnlyPrice += 1 }
                    else if !n.isEmpty { itemMissOnlyName += 1 }
                    else { itemMissNeither += 1 }
                    continue
                }
                remaining.remove(at: index)
                correctItems += 1
            }
        }
    }

    private struct Report: Encodable {
        var modelAvailable = SystemLanguageModel.default.isAvailable
        var drafts = 0, duplicates = 0
        var reviewed = Score(), finishedWithoutCheck = Score()
    }

    func testCandidateEvidenceIsNotCountedAsRecognition() {
        let fields = SplitFixture.record(amounts: [101, 200, 300, 400, 500]).current.fields
        let lines = ["FICTIONAL STORE", "2026-10-08", "FICTIONAL ITEM 0 1.01",
                     "FICTIONAL ITEM 1", "2.00", "3.00", "FICTIONAL ITEM 3", "TOTAL 15.01"].map {
            ReceiptOCRLine(id: UUID(), text: $0, engineConfidence: nil, boundingBox: nil)
        }
        var blank = fields
        blank.items = []
        blank.merchant = nil
        blank.purchaseDate = nil
        blank.total = nil
        var score = Score()
        score.add(blank, against: fields, lines: lines)
        XCTAssertEqual(score.merchantMissInRows, 1)
        XCTAssertEqual(score.dateMissInCandidates, 1)
        XCTAssertEqual(score.totalMissOnTotalRow, 1)
        XCTAssertEqual(score.itemMissSameRow, 1)
        XCTAssertEqual(score.itemMissBothSeparate, 1)
        XCTAssertEqual(score.itemMissOnlyName, 1)
        XCTAssertEqual(score.itemMissOnlyPrice, 1)
        XCTAssertEqual(score.itemMissNeither, 1)
        XCTAssertEqual(score.correctItems, 0)
        XCTAssertEqual(score.correctTotals, 0)
    }

    func testDuplicateItemsAndFailure() {
        var fields = SplitFixture.record(amounts: [101, 200], adjustments: []).current.fields
        fields.items[0].description = "Fixture"
        var prediction = fields
        prediction.items = [fields.items[0]]
        fields.items = prediction.items + prediction.items
        var score = Score()
        score.add(prediction, against: fields)
        score.add(nil, against: fields)
        XCTAssertEqual(score.correctItems, 1)
        XCTAssertEqual(score.expectedItems, 4)
        XCTAssertEqual(score.failures, 1)
    }

    private func evaluate(_ url: URL, password: String, smoke: Bool) async throws -> Report {
        let reader = try ReceiptBackupArchive.Reader(url: url, password: password)
        let permit = ReceiptOperationPermit()
        let manifest = try JSONDecoder().decode(ReceiptStore.EvaluationManifest.self,
            from: reader.read(maximum: 1024, permit: permit))
        guard manifest.format == "sliplet-evaluation-v1", manifest.count >= 0 else {
            throw ReceiptBackupError.unsupported
        }
        var report = Report(), seen = Set<Data>()
        for _ in 0..<manifest.count {
            try Task.checkCancellation()
            let label = try JSONDecoder().decode(ReceiptStore.EvaluationLabel.self,
                from: reader.read(maximum: ReceiptStore.maximumRecordBytes, permit: permit))
            let bytes = try reader.read(maximum: ReceiptStore.maximumAssetBytes, permit: permit)
            guard Data(SHA256.hash(data: bytes)) == label.sha256 else { throw ReceiptBackupError.invalidArchive }
            if smoke {
                let fixture = SplitFixture.record(amounts: [101, 200], adjustments: [(.tax, 3)])
                XCTAssertTrue(label.fields.total == fixture.current.fields.total)
                XCTAssertTrue(label.checked)
            }
            guard label.review.isFinished else { report.drafts += 1; continue }
            guard seen.insert(label.sha256).inserted else { report.duplicates += 1; continue }
            let events = Mutex<[String: Int]>([:])
            let reading: ReceiptReading?
            do {
                let reader = VisionReceiptReader(adjustment: ReceiptPhotoAdjustment(), adaptive: false, job: ReceiptRecognitionJob())
                reading = try await AppleReceiptReader.$observer.withValue({ event in
                    events.withLock { $0[event.rawValue, default: 0] += 1 }
                }) {
                    try await ReceiptRecognitionEngine.read(ReceiptImage.decodeOriginal(bytes), using: reader)
                }
            } catch {
                try Task.checkCancellation()
                reading = nil
            }
            let group: WritableKeyPath<Report, Score> = label.checked ? \.reviewed : \.finishedWithoutCheck
            let trace = events.withLock { $0 }
            report[keyPath: group].events.merge(trace, uniquingKeysWith: +)
            report[keyPath: group].checkSuggestion(reading?.extraction.suggestedMerchantHeading, against: label.fields.merchant)
            report[keyPath: group].add(reading?.draft.fields, against: label.fields, lines: reading?.extraction.rawOCR ?? [])
            if reading?.extraction.recognizer == "Apple Vision + Apple Intelligence" {
                report[keyPath: group].intelligenceSelections += 1
            }
        }
        try reader.finish()
        return report
    }

    func testExplicitBackup() async throws {
        guard let path = ProcessInfo.processInfo.environment["SLIPLET_EVALUATION_ROOT"] else {
            throw XCTSkip("Run scripts/evaluate-backup.py to opt in.")
        }
        let root = URL(fileURLWithPath: path)
        let pipe = try FileHandle(forReadingFrom: root.appendingPathComponent("password"))
        defer { try? pipe.close() }
        let password = String(decoding: try pipe.readToEnd() ?? Data(), as: UTF8.self)
        let archive = root.appendingPathComponent("input.slipleteval")
        let smoke = FileManager.default.fileExists(atPath: root.appendingPathComponent("smoke").path)
        if smoke {
            let directory = try ReceiptBackupArchive.temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let source = try ReceiptStore(directory: directory, keyProvider: ReceiptBackupTemporaryKey(bytes: Data(repeating: 41, count: 32)))
            let fixture = SplitFixture.record(amounts: [101, 200], adjustments: [(.tax, 3)])
            _ = try await source.create(extraction: fixture.original, originalImage: SyntheticFixture.imageData(),
                                        mediaType: "image/png", correction: fixture.current.fields, review: .sourceReviewed)
            try await source.exportEvaluation(to: archive, password: password, permit: ReceiptOperationPermit())
            try await source.close()
        }
        if !FileManager.default.fileExists(atPath: archive.path) {
            let backup = root.appendingPathComponent("input.slipletbackup")
            let prepared = try await ReceiptBackupPreparation.prepare(url: backup, password: password, permit: ReceiptOperationPermit())
            defer { withExtendedLifetime(prepared) {} }
            let store = try ReceiptStore(directory: prepared.directory, keyProvider: ReceiptBackupTemporaryKey(bytes: prepared.key))
            do { try await store.exportEvaluation(to: archive, password: password, permit: ReceiptOperationPermit()) }
            catch { try? await store.close(); throw error }
            try await store.close()
        }
        let report = try await evaluate(archive, password: password, smoke: smoke)
        try JSONEncoder().encode(report).write(to: root.appendingPathComponent("report.json"), options: .atomic)
        if smoke { XCTAssertEqual(report.reviewed.attempted, 1) }
    }
}
#endif
