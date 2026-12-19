#if targetEnvironment(simulator) && (DEBUG || SLIPLET_EVALUATION)
import CryptoKit
import XCTest
@testable import Sliplet

/// Development data only. Never emit per-purchase details or pass corrections to the reader.
@MainActor final class ReceiptBackupEvaluationTests: XCTestCase {
    private struct Score: Encodable {
        var attempted = 0, failures = 0, intelligenceSelections = 0
        var merchants = 0, correctMerchants = 0, dates = 0, correctDates = 0
        var totals = 0, correctTotals = 0, expectedItems = 0, predictedItems = 0, correctItems = 0

        private func normalize(_ text: String?) -> String {
            (text ?? "").uppercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }

        mutating func add(_ predicted: ReceiptFields?, against expected: ReceiptFields) {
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
                      }) else { continue }
                remaining.remove(at: index)
                correctItems += 1
            }
        }
    }

    private struct Report: Encodable {
        var drafts = 0, duplicates = 0
        var reviewed = Score(), finishedWithoutCheck = Score()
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
            let reading: ReceiptReading?
            do {
                let reader = VisionReceiptReader(adjustment: ReceiptPhotoAdjustment(), adaptive: false, job: ReceiptRecognitionJob())
                reading = try await ReceiptRecognitionEngine.read(ReceiptImage.decodeOriginal(bytes), using: reader)
            } catch {
                try Task.checkCancellation()
                reading = nil
            }
            let group: WritableKeyPath<Report, Score> = label.checked ? \.reviewed : \.finishedWithoutCheck
            report[keyPath: group].add(reading?.draft.fields, against: label.fields)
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
