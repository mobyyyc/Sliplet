import XCTest
import UIKit
import ImageIO
import UniformTypeIdentifiers
@testable import Sliplet

final class ReceiptWorkflowTests: XCTestCase, @unchecked Sendable {
    @MainActor func testSyntheticLibraryReopenWithLazyOriginals() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let extraction = try ReceiptParser.extraction(OCRResult(lines: lines("SAMPLE STORE CAD\n2026-10-07\nMILK 1.00\nTOTAL 1.00"), revision: 3))
        let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 12)).pngData { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 12))
        }
        var previous = 0
        for count in [100, 500, 2000, 10000] {
            let store = try ReceiptStore(directory: dir, keyProvider: Key())
            for _ in previous..<count {
                _ = try await store.create(extraction: extraction, originalImage: image, mediaType: "image/png")
            }
            try await store.close()
            previous = count
            let workspace = ReceiptWorkspace(directory: dir, keyProvider: Key())
            let start = CFAbsoluteTimeGetCurrent()
            workspace.activate(protectedDataAvailable: true)
            for _ in 0..<1500 where workspace.availability == .opening {
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(workspace.availability, .ready)
            XCTAssertEqual(workspace.receipts.count, count)
            XCTAssertNil(workspace.image)
            print("P43_REOPEN", count, Int((CFAbsoluteTimeGetCurrent() - start) * 1000))
            let receipt = try XCTUnwrap(workspace.receipts.first)
            workspace.open(receipt) {}
            try await wait { workspace.image != nil }
            workspace.backToWallet()
            XCTAssertNil(workspace.image)
            workspace.suspend()
        }
    }

    @MainActor func testInterruptedShutterIsRetryableAndDoesNotDiscardCompletedPhotoState() {
        let camera = ReceiptCameraModel()
        camera.state = .capturing
        camera.pause()
        camera.resume()
        guard case .failed = camera.state else { return XCTFail("Shutter must allow retry") }
        camera.state = .captured
        camera.pause()
        XCTAssertEqual(camera.state, .captured)
        camera.close()
        camera.resume()
        XCTAssertNil(camera.usePhoto())
    }

    @MainActor func testWalletFeedbackUndoUsesOnlyCurrentReceiptAndTrashToken() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        defer { model.suspend() }
        model.startImport { try SyntheticFixture.imageData() }; try await wait { model.flow == .review }
        model.draft = draft(); model.save(asDraft: false)
        try await wait { model.flow == .detail && !model.saving }
        let record = try XCTUnwrap(model.selected)
        model.organize(record, action: .archive)
        try await wait { !model.saving }
        let archive = try XCTUnwrap(model.walletFeedback)
        XCTAssertTrue(model.receipts[0].isArchived)
        await model.respondToWalletFeedback(archive)
        try await wait { !model.saving }
        XCTAssertFalse(model.receipts[0].isArchived)
        model.deleteReceipt(model.receipts[0])
        try await wait { !model.saving }
        let deletion = try XCTUnwrap(model.walletFeedback)
        await model.respondToWalletFeedback(archive)
        XCTAssertTrue(model.receipts.isEmpty)
        await model.respondToWalletFeedback(deletion)
        XCTAssertEqual(model.receipts.first?.id, record.id)
        XCTAssertTrue(model.recentlyDeleted.isEmpty)
        model.privacyCovered = true
        XCTAssertNil(model.walletFeedback)
    }

    @MainActor func testWalletPanCanChainAndReverseDuringFlight() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        defer { model.suspend() }
        let id = UUID()
        try await model.changeCustomWallets(.create(id: id, title: "Third", color: .brown, receipts: []))
        model.selectWallet(.all)
        let paging = ReceiptWalletPaging()
        paging.width = 400
        let pan = paging.gesture(workspace: model, reduceMotion: false).handle
        pan(.began, -8, -400)
        XCTAssertEqual(paging.previewScope, .all)
        pan(.changed, -180, -700)
        pan(.ended, -180, -700)
        XCTAssertTrue(paging.settling)
        // No run-loop turn between gestures. The incoming page was at x = 400 - 180.
        pan(.began, -10, -800)
        XCTAssertEqual(model.walletScope, .favorites)
        XCTAssertEqual(paging.dragX, 210, accuracy: 0.1)
        XCTAssertEqual(paging.previewScope, .all)
        pan(.changed, -280, -900)
        XCTAssertEqual(paging.previewScope, .favorites)
        pan(.ended, -280, -900)
        try await wait { !paging.settling }
        XCTAssertEqual(model.walletScope, .collection(id))
        XCTAssertEqual(paging.dragX, 0)

        pan(.began, 10, 200)
        pan(.changed, 260, 400)
        pan(.ended, 260, 400)
        pan(.began, -8, -100)
        XCTAssertEqual(paging.dragX, -148, accuracy: 0.1)
        XCTAssertEqual(paging.previewScope, .favorites)
        pan(.changed, -140, -500)
        XCTAssertEqual(paging.previewScope, .collection(id))
        pan(.ended, -140, -500)
        try await wait { !paging.settling }
        XCTAssertEqual(model.walletScope, .collection(id))
        XCTAssertNil(paging.previewScope)
    }

    @MainActor func testWalletIndicatorFollowsVisibleMidpointAndRelease() async throws {
        let model = ReceiptWorkspace(directory: directory(), keyProvider: Key())
        model.active = true
        model.receipts = []
        let paging = ReceiptWalletPaging()
        paging.width = 400
        let pan = paging.gesture(workspace: model, reduceMotion: false).handle
        pan(.began, -3, -100)
        pan(.changed, -199, -100)
        XCTAssertEqual(paging.previewScope, .all)
        pan(.changed, -201, -100)
        XCTAssertEqual(paging.previewScope, .favorites)
        pan(.changed, -197, 10)
        XCTAssertEqual(paging.previewScope, .favorites)
        pan(.changed, -180, 100)
        XCTAssertEqual(paging.previewScope, .all)
        pan(.ended, -180, -500)
        XCTAssertEqual(paging.previewScope, .all)
        try await wait { !paging.settling }
        XCTAssertEqual(model.walletScope, .favorites)
        pan(.began, 5, 100)
        pan(.changed, 205, 100)
        XCTAssertEqual(paging.previewScope, .all)
        pan(.cancelled, 205, 0)
        XCTAssertEqual(paging.previewScope, .all)
        try await wait { !paging.settling }
        XCTAssertEqual(model.walletScope, .favorites)
    }

    @MainActor func testWalletPanEdgeCancellationAndReducedMotion() async throws {
        let model = ReceiptWorkspace(directory: directory(), keyProvider: Key())
        model.active = true
        model.receipts = []
        let paging = ReceiptWalletPaging()
        paging.width = 400
        let pan = paging.gesture(workspace: model, reduceMotion: false).handle
        pan(.began, 100, 300)
        XCTAssertEqual(paging.previewScope, .all)
        XCTAssertEqual(paging.dragX, 15, accuracy: 0.1)
        pan(.ended, 100, 300)
        pan(.began, -5, -100)
        XCTAssertEqual(paging.dragX, 14.25, accuracy: 0.1)
        pan(.changed, -260, -200)
        pan(.cancelled, -260, -200)
        try await wait { !paging.settling }
        XCTAssertEqual(model.walletScope, .all)
        XCTAssertEqual(paging.dragX, 0)
        let reduced = paging.gesture(workspace: model, reduceMotion: true).handle
        reduced(.began, -30, -1500)
        XCTAssertEqual(paging.dragX, 0)
        reduced(.ended, -30, -1500)
        XCTAssertEqual(model.walletScope, .favorites)
        XCTAssertFalse(paging.settling)
        pan(.began, -100, -900)
        XCTAssertEqual(paging.dragX, -15, accuracy: 0.1)
        pan(.ended, -100, -900)
        try await wait { !paging.settling }
        XCTAssertEqual(model.walletScope, .favorites)
        XCTAssertEqual(paging.dragX, 0)
        pan(.began, 130, 600)
        pan(.ended, 130, 600)
        model.privacyCovered = true
        try await wait { !paging.settling }
        XCTAssertEqual(model.walletScope, .favorites)
        XCTAssertNil(paging.previewScope)
    }

    func testElasticStackIsOrderedReversibleAndAnchoredAtThePocket() {
        for height: CGFloat in [480, 656, 820] {
            let curve = ReceiptStackProjection(viewportHeight: height, readingY: height / 3 - 30, anchor: height - 332)
            XCTAssertEqual(curve.position(curve.anchor), curve.anchor, accuracy: 0.0001)
            for y: CGFloat in stride(from: -500, through: 2500, by: 20) {
                let visibleY = curve.position(y)
                XCTAssertEqual(curve.logicalPosition(visibleY), y, accuracy: 0.0001)
                let gap = curve.position(y + ReceiptWalletLayout.pitch) - visibleY
                XCTAssertGreaterThanOrEqual(gap, 48 - 0.0001)
                XCTAssertLessThanOrEqual(gap, 150 + 0.0001)
            }
            let focus = curve.logicalPosition(curve.readingY)
            let speed = (curve.position(focus + 0.1) - curve.position(focus - 0.1)) / 0.2
            XCTAssertEqual(speed, 150 / ReceiptWalletLayout.pitch, accuracy: 0.001)
            for pull: CGFloat in [0, 20, 100] {
                XCTAssertEqual(curve.displayedPosition(curve.anchor - pull, endPull: pull), curve.anchor - pull, accuracy: 0.001)
            }
        }
    }
    func testDeparturesClearTheScreenAndShadowsInScreenOrder() {
        let selected = CGRect(x: 30, y: 260, width: 340, height: 244)
        for height: CGFloat in [480, 656, 820] {
            for y: CGFloat in [-220, 20, 220, 300, 620, 900] {
                let frame = CGRect(x: 30, y: y, width: 340, height: 244)
                let distance = ReceiptDepartureGeometry.travel(frame: frame, selected: selected,
                    viewportHeight: height, topInset: 62, bottomInset: 34)
                if y < selected.minY {
                    XCTAssertLessThan(distance, 0)
                    XCTAssertLessThanOrEqual(frame.maxY + distance + 48, -62)
                } else {
                    XCTAssertGreaterThan(distance, 0)
                    XCTAssertGreaterThanOrEqual(frame.minY + distance - 48, height + 34)
                }
                XCTAssertEqual(frame.offsetBy(dx: 0, dy: distance).offsetBy(dx: 0, dy: -distance), frame)
            }
        }
    }
    struct Key: ReceiptStoreKeyProvider {
        func loadKey() -> Data? { Data(repeating: 0x5a, count: 32) }
        func createKey() -> Data { Data(repeating: 0x5a, count: 32) }
    }
    @MainActor func testAddingTenDemoReceiptsPreservesExistingReceiptAndSettingsAndIsIdempotent() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        let extraction = try ReceiptParser.extraction(OCRResult(lines: lines("FICTIONAL EXISTING CAD\n2026-10-07\nTEST ITEM 1.00\nSUBTOTAL 1.00\nTOTAL 1.00"), revision: 3))
        let old = try await store.create(extraction: extraction, originalImage: SyntheticFixture.imageData(), mediaType: "image/png")
        let preferences = ReceiptWalletSettings(leftSwipe: .delete, paperAppearance: .alwaysWhite)
        try await store.saveWalletSettings(preferences); try await store.close()
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        let added = await model.addFictionalDemoReceipts()
        XCTAssertEqual(added, 10); XCTAssertEqual(model.receipts.count, 11)
        XCTAssertEqual(model.receipts.first { $0.id == old.id }, old)
        XCTAssertEqual(model.walletSettings, preferences)
        let samples = model.receipts.filter { $0.id != old.id }
        XCTAssertTrue(samples.allSatisfy { ($0.current.fields.merchant ?? "").hasPrefix("DEMO ") && ReceiptCompletion.isComplete($0) })
        let repeated = await model.addFictionalDemoReceipts()
        XCTAssertEqual(repeated, 0); XCTAssertEqual(model.receipts.count, 11)
        model.suspend()
    }
    private func lines(_ text: String) -> [ReceiptOCRLine] {
        text.split(separator: "\n").map { ReceiptOCRLine(id: UUID(), text: String($0), engineConfidence: nil) }
    }
    private func directory() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("T05-unit-\(UUID())") }
    private func draft() -> ReceiptReviewDraft {
        var draft = ReceiptReviewDraft()
        draft.merchant = "FICTIONAL SHOP"; draft.date = "2026-10-07"; draft.currency = "CAD"
        draft.lines = [.init(id: UUID(), kind: "purchase", name: "FICTIONAL APPLES", quantity: "1.250", amount: "10.00", sourceLineIDs: []),
                       .init(id: UUID(), kind: "discount", name: "Coupon", quantity: "", amount: "-1.00", sourceLineIDs: []),
                       .init(id: UUID(), kind: "deposit", name: "Deposit", quantity: "", amount: "0.30", sourceLineIDs: []),
                       .init(id: UUID(), kind: "tax", name: "Tax", quantity: "", amount: "1.20", sourceLineIDs: [])]
        draft.subtotal = "9.30"; draft.total = "10.50"; draft.sourceOpened = true; draft.sourceChecked = true
        return draft
    }
    func testExactAmountsGroupedSignsAndBounds() {
        for (text, value) in [("1,234.56", Int64(123456)), ("-1,234.56", -123456), ("1,234.56-", -123456), ("$12.34", 1234), (".30", Int64.min), ("0", 0), ("0.01", 1)] {
            XCTAssertEqual(ExactInput.money(text), value == Int64.min ? nil : value)
        }
        for bad in ["1,23.45", "1,23,456.78", "1234,567.89", "1.234,56", "--1.00", "-1.00-", "NaN", "1.001", "9999999999999999999999999", "1e3"] { XCTAssertNil(ExactInput.money(bad)) }
        XCTAssertEqual(ExactInput.format(Int64.min), "-92233720368547758.08")
        XCTAssertNil(ExactInput.decimal("0")); XCTAssertNil(ExactInput.decimal("-1")); XCTAssertNil(ExactInput.decimal("1.0000000000"))
        XCTAssertEqual(ExactInput.quantity(ExactInput.decimal("0.375")), "0.375")
        XCTAssertNil(ExactInput.date("2026-02-30")); XCTAssertNotNil(ExactInput.date("2024-02-29"))
    }
    func testParserNoPartialNumbersOrFalseCurrency() {
        let p = ReceiptParser.parse(lines("NO FRILLS\n2026-10-07\nSTORE CA\nAPPLE 1,234.56\nSUBTOTAL 1,234.56\nTOTAL 1,234.56"))
        XCTAssertEqual(p.lines.first?.amount, 123456); XCTAssertEqual(p.total, 123456); XCTAssertNil(p.currency)
        XCTAssertNil(p.fields().items.first?.amount)
        XCTAssertEqual(ReceiptParser.parse(lines("COSTCO\nCA$\nAPPLE 1.00\nTOTAL 1.00")).currency, .cad)
        for bad in ["1,23.45", "1,23,456.78", "12345678.90", "1.234,56", "11.000", "1.00.30"] {
            let parsed = ReceiptParser.parse(lines("T&T\nAPPLE \(bad)\nTOTAL \(bad)"))
            XCTAssertNil(parsed.total); XCTAssertTrue(parsed.lines.isEmpty)
            XCTAssertTrue(parsed.issues.contains { $0.code == "amount_unparsed_check_source" })
        }
        let signed = ReceiptParser.parse(lines("COSTCO\nAPPLE 11.00\nCOUPON 1.00-\nTOTAL 10.00"))
        XCTAssertEqual(signed.lines.map(\.amount), [1100, -100])
    }
    func testDatePickerBridgePreservesCivilDayAcrossDSTAndTimeZones() throws {
        for zone in ["America/Toronto", "Pacific/Kiritimati", "Pacific/Pago_Pago"] {
            let timeZone = try XCTUnwrap(TimeZone(identifier: zone))
            for text in ["2024-02-29", "2026-03-08", "2026-11-01", "2026-12-31"] {
                let date = try XCTUnwrap(ReceiptDateSelection.date(text, timeZone: timeZone))
                XCTAssertEqual(ReceiptDateSelection.text(date, timeZone: timeZone), text)
            }
            XCTAssertNil(ReceiptDateSelection.date("", timeZone: timeZone))
            XCTAssertNil(ReceiptDateSelection.date("2026-02-29", timeZone: timeZone))
        }
    }
    func testGeometryGroupingOrderingAndSourceIdentity() throws {
        func obs(_ text: String, x: Double, y: Double) throws -> ReceiptOCRLine {
            .init(id: UUID(), text: text, engineConfidence: 0.9,
                  boundingBox: try ReceiptOCRBox(x: x, y: y, width: 0.2, height: 0.02))
        }
        let name = try obs("APPLE", x: 0.1, y: 0.7), amount = try obs("3.00", x: 0.7, y: 0.7001)
        let total = try obs("TOTAL 3.00", x: 0.1, y: 0.3), merchant = try obs("COSTCO CAD", x: 0.1, y: 0.9)
        let source = [total, amount, name, merchant]
        let parsed = ReceiptParser.parse(source)
        XCTAssertEqual(parsed.lines.count, 1); XCTAssertEqual(parsed.lines[0].sourceLineIDs, [name.id, amount.id])
        XCTAssertEqual(parsed.total, 300)
        let noBox = ReceiptOCRLine(id: UUID(), text: "MANUAL SOURCE", engineConfidence: nil)
        let mixed = [total, noBox, name, amount]
        XCTAssertEqual(ReceiptParser.rows(mixed).map(\.ids), mixed.map { [$0.id] })
        XCTAssertNil(ReceiptParser.parse(lines("COSTCO\n2026-02-30\nAPPLE 1.00\nTOTAL 1.00")).date)
    }
    func testLongReceiptRetainsAllRowsAndRepeatedLines() {
        let text = "NO FRILLS CAD\n2026-10-07\n" + Array(repeating: "APPLE 1.00", count: 300).joined(separator: "\n") + "\nTOTAL 300.00"
        let observations = lines(text)
        let parsed = ReceiptParser.parse(observations)
        XCTAssertEqual(parsed.lines.count, 300)
        XCTAssertEqual(Set(parsed.lines.map(\.id)).count, 300)
        XCTAssertEqual(parsed.lines.flatMap(\.sourceLineIDs).count, 300)
        XCTAssertEqual(parsed.total, 30000)
    }
    func testReconciliationDepositDiscountAndSourceGate() throws {
        var d = draft()
        XCTAssertTrue(d.reconciliation.issues.isEmpty); XCTAssertTrue(d.canFinalize)
        XCTAssertEqual(d.reconciliation.difference, 0)
        d.sourceChecked = false; d.sourceOpened = false
        XCTAssertTrue(d.canFinalize)
        d.total = "10.51"
        XCTAssertEqual(d.reconciliation.difference, 1); XCTAssertFalse(d.canFinalize); XCTAssertTrue(d.canSaveDraft)
        d.total = "10.50"; d.subtotal = "9.50"; XCTAssertFalse(d.canFinalize)
        d.subtotal = ""; XCTAssertFalse(d.canFinalize)
        d.subtotalNotPrinted = true; XCTAssertTrue(d.canFinalize)
        d.lines[1].amount = "1.00"; XCTAssertFalse(d.canFinalize)
        d.lines[0].quantity = "-1"; XCTAssertFalse(d.canSaveDraft)
    }
    func testReviewGroupsMissingFieldsByLineAndKeepsIndependentConflicts() {
        var input = draft()
        let first = input.lines[0].id, second = input.lines[1].id
        input.lines[0].name = ""
        input.lines[0].amount = ""
        input.lines[1].amount = ""
        let fixes = input.reconciliation.fixes
        XCTAssertEqual(fixes.map(\.target), [.line(first), .line(second)])
        XCTAssertEqual(fixes.first?.messages.count, 2)
        XCTAssertEqual(input.reconciliation.issues.count, 2)
        input = draft()
        input.total = "19.00"
        input.subtotal = "18.00"
        XCTAssertEqual(input.reconciliation.fixes.map(\.target), [.total, .subtotal])
        input.total = draft().total
        XCTAssertEqual(input.reconciliation.fixes.map(\.target), [.subtotal])
        input.subtotal = draft().subtotal
        XCTAssertTrue(input.reconciliation.fixes.isEmpty)
        XCTAssertTrue(input.canFinalize)
    }

    func testFirstReviewBlockerPointsToMissingReceiptField() {
        var input = draft()
        input.date = ""
        input.currency = ""
        XCTAssertEqual(input.reconciliation.firstTarget, .date)
        input.date = draft().date
        XCTAssertEqual(input.reconciliation.firstTarget, .currency)
        input.currency = draft().currency
        XCTAssertNil(input.reconciliation.firstTarget)
    }

    @MainActor func testCaptureRequestIsSingleUseAndExpires() async throws {
        let request = CaptureRequest.shared
        _ = try await CaptureReceiptIntent().perform()
        XCTAssertTrue(request.consume())
        XCTAssertFalse(request.consume())
        request.request()
        XCTAssertFalse(request.consume(now: .now.advanced(by: .seconds(31))))
        XCTAssertNil(request.pending)
    }

    @MainActor func testContinuousDraftReviewStopsWithoutLooping() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        for i in 0..<3 {
            let extraction = try ReceiptParser.extraction(OCRResult(lines: lines("TEST SHOP \(i)\nAPPLE 12.34\nTOTAL 12.34"), revision: 3))
            _ = try await store.create(extraction: extraction, originalImage: SyntheticFixture.imageData(), mediaType: "image/png")
        }
        try await store.close()
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true)
        defer { model.suspend() }
        try await wait { model.availability == .ready }
        let drafts = model.activeSavedDrafts
        XCTAssertEqual(drafts.count, 3)
        model.resumeSavedDraft(try XCTUnwrap(drafts.first).id)
        for (i, record) in drafts.enumerated() {
            try await wait { model.flow == .review && !model.saving }
            XCTAssertEqual(model.selected?.id, record.id)
            model.updateDraft { $0.merchant = "CHECKED \(i)" }
            model.save(asDraft: true)
            try await wait { model.flow == .detail && !model.saving }
            XCTAssertEqual(model.nextDraftIDs, drafts.dropFirst(i + 1).map(\.id))
            model.privacyCovered = true
            XCTAssertTrue(model.nextDraftIDs.isEmpty)
            model.privacyCovered = false
            model.reviewNextDraft()
        }
        XCTAssertEqual(model.flow, .detail)
        XCTAssertEqual(model.activeSavedDrafts.count, 3)
        model.backToWallet()
        XCTAssertTrue(model.nextDraftIDs.isEmpty)
    }

    @MainActor func testReviewInboxKeepsSavedDraftAcrossFilters() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        let extraction = try ReceiptParser.extraction(OCRResult(lines: lines("TEST SHOP\nAPPLE 12.34\nTOTAL 12.34"), revision: 3))
        let draft = try await store.create(extraction: extraction, originalImage: SyntheticFixture.imageData(), mediaType: "image/png")
        try await store.close()
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true)
        defer { model.suspend() }
        try await wait { model.availability == .ready }
        XCTAssertEqual(model.reviewInboxCount, 1)
        model.includeArchived = true
        XCTAssertTrue(model.hasBrowseFilters)
        XCTAssertEqual(model.reviewInboxCount, 1)
        model.resumeSavedDraft(draft.id)
        try await wait { model.flow == .review }
        XCTAssertEqual(model.selected?.id, draft.id)
        XCTAssertTrue(model.includeArchived)
    }

    func testCurrencyUnknownEditableDraftRoundTripAndAtomicCorrection() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        let extraction = try ReceiptParser.extraction(OCRResult(lines: lines("NO FRILLS\nAPPLE 12.34\nTOTAL 12.34"), revision: 3))
        var d = ReceiptReviewDraft(parsed: try JSONDecoder().decode(ParsedReceipt.self, from: extraction.rawParserOutput))
        XCTAssertEqual(d.currency, ""); XCTAssertTrue(d.canSaveDraft)
        XCTAssertNil(d.fields.total)
        let raw = try JSONEncoder().encode(d)
        let record = try await store.create(extraction: extraction, originalImage: SyntheticFixture.imageData(), mediaType: "image/png", correction: d.fields, reviewInput: raw)
        XCTAssertEqual(record.revisions.count, 2); XCTAssertEqual(record.original, extraction)
        try await store.close()
        let reopened = try ReceiptStore(directory: dir, keyProvider: Key())
        let fetched = try await reopened.receipt(id: record.id)
        let loaded = try XCTUnwrap(fetched)
        XCTAssertEqual(try JSONDecoder().decode(ReceiptReviewDraft.self, from: XCTUnwrap(loaded.current.reviewInput)), d)
        XCTAssertFalse(ReceiptCompletion.isComplete(loaded))
        d.currency = "CAD"; d.date = "2026-10-07"; d.subtotalNotPrinted = true; d.sourceOpened = true; d.sourceChecked = true
        let revised = try await reopened.revise(id: record.id, expectedRevision: loaded.current.id, fields: d.fields, review: .sourceReviewed, reviewInput: JSONEncoder().encode(d))
        XCTAssertEqual(revised.original, extraction); XCTAssertEqual(revised.current.fields.total?.minorUnits, 1234); XCTAssertTrue(ReceiptCompletion.isComplete(revised))
        try await reopened.delete(id: record.id)
        let empty = try await reopened.receipts()
        XCTAssertTrue(empty.isEmpty); try await reopened.close()
    }
    func testRevocationAtWriteFaultRollsBackWithoutOrphanOrDuplicate() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let lease = ReceiptOperationPermit()
        let store = try ReceiptStore(directory: dir, keyProvider: Key(), fault: { point in if point == .beforeCommit { lease.revoke() } })
        let extraction = try ReceiptParser.extraction(OCRResult(lines: lines("COSTCO CAD\nAPPLE 1.00\nTOTAL 1.00"), revision: 3))
        do { _ = try await store.create(extraction: extraction, originalImage: SyntheticFixture.imageData(), mediaType: "image/png", correction: draft().fields, permit: lease); XCTFail("Revoked save must roll back") }
        catch is CancellationError { }
        let empty = try await store.receipts()
        XCTAssertTrue(empty.isEmpty)
        try await store.close()
        let reopened = try ReceiptStore(directory: dir, keyProvider: Key())
        _ = try await reopened.create(extraction: extraction, originalImage: SyntheticFixture.imageData(), mediaType: "image/png", correction: draft().fields)
        let retried = try await reopened.receipts()
        XCTAssertEqual(retried.count, 1)
        try await reopened.purgeAllReceipts(); try await reopened.close()
    }
    func testRevokedRevisionAndDeleteLeaveCommittedReceiptUnchanged() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        let extraction = try ReceiptParser.extraction(OCRResult(lines: lines("COSTCO CAD\nAPPLE 1.00\nTOTAL 1.00"), revision: 3))
        let old = try await store.create(extraction: extraction, originalImage: SyntheticFixture.imageData(), mediaType: "image/png")
        let permit = ReceiptOperationPermit(); permit.revoke()
        do { _ = try await store.revise(id: old.id, expectedRevision: old.current.id, fields: draft().fields, review: .sourceReviewed, permit: permit); XCTFail("Revoked edit must fail") } catch is CancellationError { }
        do { try await store.delete(id: old.id, permit: permit); XCTFail("Revoked delete must fail") } catch is CancellationError { }
        let unchanged = try await store.receipt(id: old.id)
        XCTAssertEqual(unchanged, old)
        try await store.close()
    }
    @MainActor private func wait(_ predicate: () -> Bool) async throws {
        for _ in 0..<500 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Timed out waiting for a synthetic workflow state")
    }
    @MainActor func testBackgroundClearsStateAndFreshForegroundWaitsForClose() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        model.startImport { try SyntheticFixture.imageData() }
        try await wait { model.flow == .review }
        model.draft = draft(); model.showSource()
        model.suspend()
        XCTAssertNil(model.image); XCTAssertNil(model.extraction); XCTAssertNil(model.selected)
        XCTAssertTrue(model.receipts.isEmpty); XCTAssertEqual(model.draft, ReceiptReviewDraft()); XCTAssertFalse(model.sourceVisible)
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        XCTAssertEqual(model.flow, .wallet); XCTAssertTrue(model.receipts.isEmpty)
        model.activate(protectedDataAvailable: false); XCTAssertEqual(model.availability, .closed)
        model.suspend()
    }
    @MainActor func testQuickCaptureSurvivesImmediateLockAndRequiresReview() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let bytes = try SyntheticFixture.imageData()
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true)
        try await wait { model.availability == .ready }
        model.quickCapture(bytes)
        model.suspend()
        model.activate(protectedDataAvailable: true)
        try await wait { model.quickRead == .ready || model.quickRead == .failed }
        XCTAssertEqual(model.quickRead, .ready)
        XCTAssertEqual(model.flow, .wallet)
        XCTAssertEqual(model.reviewInboxCount, 1)
        XCTAssertTrue(model.receipts.isEmpty)
        XCTAssertNil(model.image)
        model.suspend()
        model.activate(protectedDataAvailable: true)
        try await wait { model.availability == .ready }
        XCTAssertEqual(model.quickRead, .ready)
        model.resumePendingImport()
        try await wait { model.flow == .review }
        XCTAssertEqual(model.image?.originalBytes, bytes)
        XCTAssertFalse(model.extraction?.rawOCR.isEmpty ?? true)
        XCTAssertFalse(model.aiUploadStarted)
        XCTAssertTrue(model.receipts.isEmpty)
        model.suspend()
    }

    func testQuickCaptureCannotOverwriteOrResurrectAnImport() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        let bytes = try SyntheticFixture.imageData()
        let permit = ReceiptOperationPermit()
        let source = ReceiptImportCheckpoint(id: UUID(), fromCamera: true, adjustment: .init(),
            step: 0, useAI: false, covers: [], review: nil, quickRead: .queued)
        try await store.saveQuickCapture(source, bytes: bytes)
        do {
            try await store.saveQuickCapture(source, bytes: bytes)
            XCTFail("A second capture must not replace the first")
        } catch ReceiptStoreError.editConflict {}
        let (manual, _) = try await store.readPendingImport(takingOver: permit)
        XCTAssertNil(manual.quickRead)
        do {
            try await store.finishQuickRead(source, review: nil, permit: permit)
            XCTFail("Manual review took over")
        } catch ReceiptStoreError.editConflict {}
        try await store.discardPendingImport(permit: permit)
        do {
            try await store.finishQuickRead(source, review: nil, permit: permit)
            XCTFail("Discard must win")
        } catch ReceiptStoreError.editConflict {}
        try await store.saveQuickCapture(source, bytes: bytes)
        try await store.finishQuickRead(source, review: nil, permit: permit)
        let (retry, photo) = try await store.readPendingImport()
        XCTAssertEqual(retry.quickRead, .failed)
        XCTAssertEqual(photo.originalBytes, bytes)
        XCTAssertNil(retry.review)
        try await store.close()
    }

    @MainActor func testPendingImportReopensOriginalAndAppliedReviewInFreshWorkspace() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let bytes = try SyntheticFixture.imageData()
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        model.startImport(chooseRecognition: true) { bytes }
        try await wait { model.flow == .preparingUpload }
        let adjustment = ReceiptPhotoAdjustment(turns: 1, crop: CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.7))
        let cover = CGRect(x: 0.1, y: 0.12, width: 0.5, height: 0.1)
        model.importAdjustment = adjustment
        model.importStep = .upload; model.importCovers = [cover]
        model.suspend()
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        XCTAssertTrue(model.hasPendingImport); XCTAssertNil(model.image)
        model.resumePendingImport(); try await wait { model.flow == .preparingUpload }
        XCTAssertEqual(model.image?.bytes, bytes); XCTAssertEqual(model.importAdjustment, adjustment)
        XCTAssertEqual(model.importCovers, [cover]); XCTAssertEqual(model.importStep, .privacy)
        model.manualReview()
        var input = draft()
        input.sourceOpened = false; input.sourceChecked = false
        let cleanInput = input
        model.updateDraft { $0 = cleanInput }
        model.flushImportCheckpoint()
        let reopened = ReceiptWorkspace(directory: dir, keyProvider: Key())
        try await wait { model.hasPendingImport }
        // Read the persisted edit from another session, without sharing workspace state.
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        var persisted: ReceiptReviewDraft?
        for _ in 0..<100 {
            let snapshot = try await store.readPendingImport().0
            persisted = snapshot.review?.draft
            if persisted?.merchant == input.merchant { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(persisted?.fields, input.fields)
        try await store.close()
        model.suspend()
        reopened.activate(protectedDataAvailable: true); try await wait { reopened.availability == .ready }
        XCTAssertTrue(reopened.hasPendingImport); XCTAssertNil(reopened.image)
        reopened.resumePendingImport(); try await wait { reopened.flow == .review }
        XCTAssertEqual(reopened.draft.fields, input.fields)
        XCTAssertEqual(reopened.image?.bytes, bytes)
        reopened.save(asDraft: true); try await wait { reopened.flow == .detail && !reopened.saving }
        XCTAssertFalse(reopened.hasPendingImport); XCTAssertEqual(reopened.receipts.count, 1)
        let savedDraft = try XCTUnwrap(reopened.receipts.first)
        XCTAssertFalse(ReceiptCompletion.isComplete(savedDraft))
        reopened.open(savedDraft); try await wait { reopened.image != nil }
        reopened.edit()
        XCTAssertTrue(reopened.draft.canFinalize)
        reopened.save(asDraft: false); try await wait { reopened.flow == .detail && !reopened.saving }
        let finished = try XCTUnwrap(reopened.selected)
        XCTAssertEqual(finished.id, savedDraft.id)
        XCTAssertEqual(finished.current.review, .finished)
        XCTAssertTrue(ReceiptCompletion.isComplete(finished))
        let savedInput = try JSONDecoder().decode(ReceiptReviewDraft.self, from: XCTUnwrap(finished.current.reviewInput))
        XCTAssertFalse(savedInput.sourceOpened); XCTAssertFalse(savedInput.sourceChecked)
        reopened.suspend()
        reopened.activate(protectedDataAvailable: true); try await wait { reopened.availability == .ready }
        XCTAssertFalse(reopened.hasPendingImport); XCTAssertEqual(reopened.receipts.count, 1)
        reopened.suspend()
    }

    @MainActor func testQueueFilesSkipsKnownPhotosAndKeepsTheUnfinishedImport() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let inbox = SharedReceiptInbox(directory: dir.appendingPathComponent("inbox"))
        let original = try SyntheticFixture.imageData()
        let image = try XCTUnwrap(UIImage(data: original))
        let waitingPhoto = try XCTUnwrap(image.jpegData(compressionQuality: 0.80))
        let savedPhoto = try XCTUnwrap(image.jpegData(compressionQuality: 0.30))
        let newPhoto = try XCTUnwrap(image.jpegData(compressionQuality: 0.60))
        try inbox.add(waitingPhoto)
        let previouslyWaiting = try inbox.pendingIDs()
        let pendingURL = dir.appendingPathComponent("unfinished.png")
        let waitingURL = dir.appendingPathComponent("waiting.jpg")
        let savedURL = dir.appendingPathComponent("saved.jpg")
        let newURL = dir.appendingPathComponent("new.jpg")
        let invalidURL = dir.appendingPathComponent("invalid.png")
        try original.write(to: pendingURL)
        try waitingPhoto.write(to: waitingURL)
        try savedPhoto.write(to: savedURL)
        try newPhoto.write(to: newURL)
        try Data("not an image".utf8).write(to: invalidURL)

        let walletDirectory = dir.appendingPathComponent("wallet")
        let store = try ReceiptStore(directory: walletDirectory, keyProvider: Key())
        let extraction = try ReceiptParser.extraction(OCRResult(lines: lines("FICTIONAL SHOP\nTOTAL 1.00"), revision: 3))
        _ = try await store.create(extraction: extraction, originalImage: savedPhoto, mediaType: "image/jpeg")
        try await store.close()

        let model = ReceiptWorkspace(directory: walletDirectory, keyProvider: Key(), sharedInbox: inbox)
        defer { model.suspend() }
        model.activate(protectedDataAvailable: true)
        try await wait { model.availability == .ready }
        await model.refreshSharedReceipts()
        model.importFile(pendingURL, chooseRecognition: true)
        try await wait { model.flow == .preparingUpload && model.hasPendingImport }
        let adjustment = ReceiptPhotoAdjustment(turns: 1)
        model.importAdjustment = adjustment
        model.pauseImport()
        try await wait { model.flow == .wallet && !model.saving && model.hasPendingImport }

        model.queueFiles([newURL, invalidURL]) { _ in XCTFail("An invalid file should reject the whole batch") }
        try await wait { !model.saving && model.sharedReceiptError != nil }
        XCTAssertEqual(try inbox.pendingIDs(), previouslyWaiting)
        XCTAssertTrue(model.hasPendingImport)

        var result: SharedReceiptInbox.Addition?
        model.queueFiles([pendingURL, waitingURL, savedURL, newURL, newURL]) { result = $0 }
        try await wait { result != nil }
        let added = try XCTUnwrap(result)
        let waiting = try inbox.pendingIDs()
        XCTAssertEqual(added.duplicatesSkipped, 4)
        XCTAssertEqual(waiting, previouslyWaiting + added.ids)
        XCTAssertEqual(waiting, model.sharedReceiptIDs)
        XCTAssertEqual(try added.ids.map { try inbox.read($0) }, [newPhoto])
        XCTAssertTrue(model.hasPendingImport)

        model.resumePendingImport()
        try await wait { model.flow == .preparingUpload }
        XCTAssertEqual(model.image?.bytes, original)
        XCTAssertEqual(model.importAdjustment, adjustment)
    }

    @MainActor func testNewSaveCanReviewNextWaitingPhotoDirectly() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let inbox = SharedReceiptInbox(directory: dir.appendingPathComponent("inbox"))
        let original = try SyntheticFixture.imageData()
        let image = try XCTUnwrap(UIImage(data: original))
        let next = try XCTUnwrap(image.jpegData(compressionQuality: 0.82))
        let later = try XCTUnwrap(image.jpegData(compressionQuality: 0.40))
        try inbox.add(original)
        try inbox.add(next)
        try inbox.add(later)
        let queued = try inbox.pendingIDs()
        XCTAssertEqual(queued.count, 3)
        let first = try XCTUnwrap(queued.first)
        let last = try XCTUnwrap(queued.last)
        let model = ReceiptWorkspace(directory: dir.appendingPathComponent("wallet"), keyProvider: Key(), sharedInbox: inbox)
        defer { model.suspend() }
        model.activate(protectedDataAvailable: true)
        try await wait { model.availability == .ready }
        await model.refreshSharedReceipts()
        model.reviewSharedReceipt(first)
        try await wait { model.flow == .preparingUpload }

        model.manualReview()
        model.draft = draft()
        model.save(asDraft: true)
        try await wait { model.flow == .detail && !model.saving }
        let saved = try XCTUnwrap(model.selected)
        XCTAssertEqual(model.postSaveQueueCount, 2)
        XCTAssertEqual(model.saveConfirmationTitle, "Draft saved")
        XCTAssertNil(model.notice, "The save confirmation must not persist in Settings")
        model.privacyCovered = true
        model.privacyCovered = false
        XCTAssertNil(model.saveConfirmationTitle)
        XCTAssertEqual(model.completionFeedback, 1)

        model.reviewSharedReceipt(last)
        XCTAssertEqual(model.selected?.id, saved.id, "The detail shortcut must target the first waiting photo")
        model.reviewNextAfterSaving()
        try await wait { model.flow == .preparingUpload }
        XCTAssertNil(model.saveConfirmationTitle)
        XCTAssertEqual(model.completionFeedback, 1)
        XCTAssertEqual(model.image?.bytes, next)
        XCTAssertEqual(model.sharedReceiptIDs, [last])
        XCTAssertEqual(try inbox.pendingIDs(), [last])
        XCTAssertEqual(model.receipts.map(\.id), [saved.id])

        model.cancelImport()
        try await wait { model.flow == .wallet && !model.saving }
        model.open(saved)
        try await wait { model.flow == .detail && model.image != nil }
        XCTAssertEqual(model.postSaveQueueCount, 0, "Reopening a saved receipt is ordinary browsing")
        XCTAssertEqual(model.image?.bytes, original)
        XCTAssertEqual(try inbox.pendingIDs(), [last])
    }

    @MainActor func testCameraHandoffUsesOrientedPreviewAndPreservesOriginalOnSingleSave() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let image = try SyntheticFixture.imageData()
        let source = try XCTUnwrap(CGImageSourceCreateWithData(image as CFData, nil))
        let frame = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let jpeg = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, frame, [kCGImagePropertyOrientation: CGImagePropertyOrientation.right.rawValue] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let original = jpeg as Data

        let workspace = ReceiptWorkspace(directory: dir, keyProvider: Key())
        workspace.activate(protectedDataAvailable: true); try await wait { workspace.availability == .ready }
        workspace.startImport(chooseRecognition: true, fromCamera: true) { original }
        try await wait { workspace.flow == .preparingUpload && workspace.hasPendingImport }
        let preview = try XCTUnwrap(workspace.takeCameraImportPreview()?.cgImage)
        XCTAssertEqual(preview.width, frame.height)
        XCTAssertEqual(preview.height, frame.width)
        XCTAssertNil(workspace.takeCameraImportPreview())
        XCTAssertEqual(workspace.image?.bytes, original)

        workspace.manualReview()
        workspace.draft = draft()
        workspace.save(asDraft: true)
        workspace.save(asDraft: true)
        try await wait { workspace.flow == .detail && !workspace.saving }
        workspace.suspend()
        workspace.activate(protectedDataAvailable: true); try await wait { workspace.availability == .ready }
        XCTAssertEqual(workspace.receipts.count, 1)
        XCTAssertFalse(workspace.hasPendingImport)
        workspace.open(try XCTUnwrap(workspace.receipts.first))
        try await wait { workspace.image != nil }
        XCTAssertEqual(workspace.image?.bytes, original)
        XCTAssertEqual(workspace.image?.orientation, .right)
        workspace.suspend()
    }

    @MainActor func testExactPhotoResumesAndOpensAnArchivedReceiptWithoutSavingAnother() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        let image = try SyntheticFixture.imageData()
        let extraction = try ReceiptParser.extraction(OCRResult(lines: [], revision: 0))
        let original = try await store.create(extraction: extraction, originalImage: image, mediaType: "image/png")
        let archived = try await store.organize(id: original.id, expectedRevision: original.current.id, action: .archive)
        try await store.close()

        let workspace = ReceiptWorkspace(directory: dir, keyProvider: Key())
        workspace.activate(protectedDataAvailable: true); try await wait { workspace.availability == .ready }
        workspace.startImport(chooseRecognition: true, fromCamera: true) { image }
        try await wait { workspace.photoDuplicatePrompt?.id == archived.id && workspace.hasPendingImport }
        XCTAssertNil(workspace.extraction)
        workspace.suspend()
        workspace.activate(protectedDataAvailable: true); try await wait { workspace.availability == .ready }
        workspace.resumePendingImport()
        try await wait { workspace.photoDuplicatePrompt?.id == archived.id }
        workspace.openSavedDuplicate(archived)
        try await wait { workspace.flow == .detail && workspace.image != nil }
        XCTAssertEqual(workspace.selected, archived)
        XCTAssertEqual(workspace.receipts, [archived])
        XCTAssertFalse(workspace.hasPendingImport)
        workspace.suspend()
        workspace.activate(protectedDataAvailable: true); try await wait { workspace.availability == .ready }
        XCTAssertFalse(workspace.hasPendingImport)
        XCTAssertEqual(workspace.receipts, [archived])
        workspace.suspend()
    }

    @MainActor func testExplicitExactCopyDecisionSurvivesBackgroundUntilSaving() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        let image = try SyntheticFixture.imageData()
        let extraction = try ReceiptParser.extraction(OCRResult(lines: [], revision: 0))
        let original = try await store.create(extraction: extraction, originalImage: image, mediaType: "image/png")
        try await store.close()
        let workspace = ReceiptWorkspace(directory: dir, keyProvider: Key())
        workspace.activate(protectedDataAvailable: true); try await wait { workspace.availability == .ready }
        workspace.startImport(chooseRecognition: true) { image }
        try await wait { workspace.photoDuplicatePrompt?.id == original.id }
        workspace.continueDuplicatePhoto()
        XCTAssertNil(workspace.photoDuplicatePrompt)
        workspace.suspend()
        workspace.activate(protectedDataAvailable: true); try await wait { workspace.availability == .ready }
        workspace.resumePendingImport()
        try await wait { workspace.flow == .preparingUpload }
        XCTAssertNil(workspace.photoDuplicatePrompt)
        workspace.manualReview()
        let input = draft()
        workspace.updateDraft { $0 = input }
        XCTAssertNil(workspace.duplicateBeforeImportSave)
        workspace.save(asDraft: true)
        try await wait { workspace.flow == .detail && !workspace.saving }
        XCTAssertEqual(workspace.receipts.count, 2)
        XCTAssertNotEqual(workspace.selected?.id, original.id)
        XCTAssertFalse(workspace.hasPendingImport)
        workspace.suspend()
    }

    @MainActor func testPossibleDuplicateRequiresMatchingBasketAndFinancialDetails() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        let image = try SyntheticFixture.imageData()
        var fields = draft().fields
        fields.items.append(.init(id: UUID(), description: "FICTIONAL BREAD", sku: "ABC-12", quantity: nil,
                                  unitPrice: nil, amount: .init(minorUnits: 330, currency: .cad),
                                  taxMarker: nil, sourceLineIDs: []))
        fields.subtotal = .init(minorUnits: 1260, currency: .cad)
        fields.total = .init(minorUnits: 1380, currency: .cad)
        let extraction = try ReceiptParser.extraction(OCRResult(lines: [], revision: 0))
        let original = try await store.create(extraction: extraction, originalImage: image, mediaType: "image/png",
                                              correction: fields, review: .sourceReviewed)
        try await store.close()

        var incoming = fields
        incoming.merchant = "  Fictional  Shop "
        incoming.items.reverse()
        let match = ReceiptImportMatch.similarReceipt(incoming, in: [original])
        XCTAssertEqual(match?.id, original.id)
        // Equal totals and merchant/date are also consistent with a different purchase.
        incoming.items[0].description = "FICTIONAL TEA"
        XCTAssertNil(ReceiptImportMatch.similarReceipt(incoming, in: [original]))
        incoming = fields
        incoming.items[1].sku = "ABC-99"
        XCTAssertNil(ReceiptImportMatch.similarReceipt(incoming, in: [original]))
        incoming = fields
        incoming.items[1].amount = nil
        XCTAssertNil(ReceiptImportMatch.similarReceipt(incoming, in: [original]))
        incoming = fields
        incoming.items[1].quantity = try .init(coefficient: 2, scale: 0)
        XCTAssertNil(ReceiptImportMatch.similarReceipt(incoming, in: [original]))
        incoming = fields
        incoming.adjustments[0].amount = .init(minorUnits: -90, currency: .cad)
        XCTAssertNil(ReceiptImportMatch.similarReceipt(incoming, in: [original]))
        incoming = fields
        incoming.items.removeLast()
        XCTAssertNil(ReceiptImportMatch.similarReceipt(incoming, in: [original]))
    }

    @MainActor func testTransientFirstCheckpointFailureStillResumesPhotoAndEdits() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let bytes = try SyntheticFixture.imageData()
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        let database = try ReceiptSQLiteDatabase(url: dir.appendingPathComponent("receipts.sqlite"), create: false)
        try database.run("""
            CREATE TRIGGER reject_initial_import_checkpoint BEFORE INSERT ON metadata
            WHEN NEW.name = 'pending-import' BEGIN SELECT RAISE(ABORT, 'Fictional checkpoint failure'); END
            """)
        model.startImport(chooseRecognition: true) { bytes }
        try await wait { model.importCheckpointError != nil }
        XCTAssertEqual(model.flow, .preparingUpload)
        XCTAssertFalse(model.hasPendingImport)
        XCTAssertEqual(model.image?.bytes, bytes)
        try database.run("DROP TRIGGER reject_initial_import_checkpoint")
        try database.close()

        let adjustment = ReceiptPhotoAdjustment(turns: 1, crop: CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.7))
        model.importAdjustment = adjustment
        model.importStep = .photo
        // Backgrounding drains the latest snapshot even before an intermediate checkpoint has written.
        model.suspend()
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        XCTAssertTrue(model.hasPendingImport)
        model.resumePendingImport(); try await wait { model.flow == .preparingUpload }
        XCTAssertEqual(model.image?.bytes, bytes)
        XCTAssertEqual(model.importAdjustment, adjustment)
        XCTAssertEqual(model.importStep, .photo)
        XCTAssertTrue(model.receipts.isEmpty)
        model.suspend()
    }

    @MainActor func testLegacyMethodCheckpointReopensPhotoWithEditsAndCovers() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        let bytes = try SyntheticFixture.imageData()
        let adjustment = ReceiptPhotoAdjustment(turns: 1, crop: CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.7))
        let cover = CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)
        try await store.writePendingImport(ReceiptImportCheckpoint(id: UUID(), fromCamera: true,
            adjustment: adjustment, step: 1, useAI: true, covers: [cover], review: nil), original: bytes)
        try await store.close()

        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true)
        try await wait { model.availability == .ready && model.hasPendingImport }
        model.resumePendingImport()
        try await wait { model.flow == .preparingUpload }
        XCTAssertEqual(model.importStep, .photo)
        XCTAssertEqual(model.importAdjustment, adjustment)
        XCTAssertEqual(model.importCovers, [cover])
        XCTAssertEqual(model.image?.bytes, bytes)
        XCTAssertTrue(model.importFromCamera)
        XCTAssertFalse(model.aiUploadStarted)
        model.suspend()
    }

    @MainActor func testUnfinishedImportReplacementKeepsCheckpointUntilNewPhotoCommits() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let original = try SyntheticFixture.imageData()
        let source = try XCTUnwrap(UIImage(data: original))
        let replacement = try XCTUnwrap(source.jpegData(compressionQuality: 0.9))
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true)
        try await wait { model.availability == .ready }
        model.startImport(chooseRecognition: true) { original }
        try await wait { model.flow == .preparingUpload }
        let adjustment = ReceiptPhotoAdjustment(turns: 1, crop: CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.7))
        model.importAdjustment = adjustment
        model.importStep = .privacy
        let cover = CGRect(x: 0.125, y: 0.125, width: 0.25, height: 0.25)
        model.importCovers = [cover]
        model.suspend()
        model.activate(protectedDataAvailable: true)
        try await wait { model.availability == .ready }

        model.startImport(replacingPendingImport: true) { Data([0, 1, 2]) }
        try await wait { model.flow == .wallet && model.importCheckpointError != nil }
        XCTAssertTrue(model.hasPendingImport)
        model.startImport(replacingPendingImport: true) { replacement }
        try await wait { model.importReplacementReady }
        model.cancelImportReplacement()
        XCTAssertFalse(model.importReplacementReady)
        XCTAssertTrue(model.hasPendingImport)

        let database = try ReceiptSQLiteDatabase(url: dir.appendingPathComponent("receipts.sqlite"), create: false)
        try database.run("""
            CREATE TRIGGER reject_replacement BEFORE INSERT ON metadata
            WHEN NEW.name = 'pending-import' BEGIN SELECT RAISE(ABORT, 'Fictional replacement failure'); END
            """)
        model.startImport(replacingPendingImport: true) { replacement }
        try await wait { model.importReplacementReady }
        model.confirmImportReplacement()
        try await wait { model.flow == .wallet && model.importCheckpointError != nil }
        try database.run("DROP TRIGGER reject_replacement")
        try database.close()

        model.resumePendingImport()
        try await wait { model.flow == .preparingUpload }
        XCTAssertEqual(model.image?.bytes, original)
        XCTAssertEqual(model.importAdjustment, adjustment)
        XCTAssertEqual(model.importStep, .privacy)
        XCTAssertEqual(model.importCovers, [cover])

        model.suspend()
        model.activate(protectedDataAvailable: true)
        try await wait { model.availability == .ready }
        model.startImport(chooseRecognition: true, fromCamera: true, replacingPendingImport: true) { replacement }
        try await wait { model.importReplacementReady }
        XCTAssertNil(model.takeCameraImportPreview())
        model.confirmImportReplacement()
        try await wait { model.flow == .preparingUpload }
        XCTAssertNotNil(model.takeCameraImportPreview())
        model.suspend()
        model.activate(protectedDataAvailable: true)
        try await wait { model.availability == .ready }
        model.resumePendingImport()
        try await wait { model.flow == .preparingUpload }
        XCTAssertEqual(model.image?.bytes, replacement)
        XCTAssertEqual(model.importStep, .photo)
        XCTAssertEqual(model.importAdjustment, ReceiptPhotoAdjustment())
        XCTAssertTrue(model.importFromCamera)
        XCTAssertTrue(model.importCovers.isEmpty)
        XCTAssertTrue(model.receipts.isEmpty)
        model.suspend()
    }

    @MainActor func testDiscardClearsPendingImportAcrossSession() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        model.startImport(chooseRecognition: true) { try SyntheticFixture.imageData() }
        try await wait { model.flow == .preparingUpload }
        model.suspend()
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        XCTAssertTrue(model.hasPendingImport)
        model.discardPendingImport()
        try await wait { !model.saving }
        XCTAssertFalse(model.hasPendingImport); XCTAssertNil(model.image)
        model.suspend()
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        XCTAssertFalse(model.hasPendingImport); XCTAssertTrue(model.receipts.isEmpty)
        model.suspend()
    }

    @MainActor func testCancelledImportCannotRepopulateNewSessionAndEditsResetReview() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        model.startImport { try await Task.sleep(for: .milliseconds(80)); return try SyntheticFixture.imageData() }
        model.cancelImport(); try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(model.image); XCTAssertEqual(model.flow, .wallet)
        model.startImport { try await Task.sleep(for: .milliseconds(100)); return try SyntheticFixture.imageData() }
        model.suspend(); model.activate(protectedDataAvailable: true)
        try await wait { model.availability == .ready }; try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(model.image); XCTAssertEqual(model.flow, .wallet)
        model.draft = draft(); model.updateDraft { $0.merchant = "CHANGED SYNTHETIC" }
        XCTAssertTrue(model.draft.sourceOpened); XCTAssertFalse(model.draft.sourceChecked)
        model.draft.sourceOpened = true; model.draft.sourceChecked = true
        XCTAssertTrue(model.draft.sourceChecked) // Confirmation does not reset itself.
        model.suspend()
    }
    @MainActor func testManualFallbackForNoTextAndMalformedInput() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        model.startImport { Data([0, 1, 2, 3]) }; try await wait { model.flow == .failed }
        XCTAssertNil(model.image)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let blank = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100), format: format).pngData { _ in UIColor.white.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: 100, height: 100)) }
        model.startImport { blank }; try await wait { model.flow == .failed }
        XCTAssertNotNil(model.image); model.manualReview(); XCTAssertEqual(model.flow, .review)
        XCTAssertNotNil(model.extraction); model.draft = draft(); model.save(asDraft: false)
        try await wait { model.flow == .detail }
        XCTAssertTrue(ReceiptCompletion.isComplete(try XCTUnwrap(model.selected)))
        model.deleteSelected(); try await wait { model.flow == .wallet }; XCTAssertTrue(model.receipts.isEmpty)
        model.suspend()
    }
    @MainActor func testOrientedDisplayAndVisionGeometryOnMirroredRotation() async throws {
        let png = try SyntheticFixture.imageData()
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let cg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let out = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, cg, [kCGImagePropertyOrientation: 5] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let bytes = out as Data
        let display = try XCTUnwrap(ReceiptDisplayImage.make(bytes))
        XCTAssertEqual(display.imageOrientation, .up)
        XCTAssertEqual(display.size.width / display.size.height, CGFloat(cg.height) / CGFloat(cg.width), accuracy: 0.001)
        let result = try await Task.detached { try ReceiptRecognitionJob().run(ReceiptImage.decode(bytes)) }.value
        XCTAssertFalse(result.lines.isEmpty)
        XCTAssertTrue(result.lines.allSatisfy { $0.boundingBox != nil })
        let rendered = try XCTUnwrap(display.cgImage)
        for box in result.lines.compactMap(\.boundingBox) {
            let rect = CGRect(x: box.x * Double(rendered.width), y: (1 - box.y - box.height) * Double(rendered.height),
                              width: box.width * Double(rendered.width), height: box.height * Double(rendered.height))
            let crop = try XCTUnwrap(rendered.cropping(to: rect.integral))
            var pixels = [UInt8](repeating: 255, count: 32 * 32 * 4)
            let dark = pixels.withUnsafeMutableBytes { pointer -> Int in
                let context = CGContext(data: pointer.baseAddress, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.draw(crop, in: CGRect(x: 0, y: 0, width: 32, height: 32))
                return stride(from: 0, to: 32 * 32 * 4, by: 4).filter { pointer[$0] < 200 && pointer[$0 + 1] < 200 && pointer[$0 + 2] < 200 }.count
            }
            XCTAssertGreaterThan(dark, 2, "Oriented OCR regions must contain printed ink in the display image")
        }
        XCTAssertEqual(try ReceiptImage.decode(bytes).bytes, bytes)
    }
    @MainActor func testDeniedInputAndSaveDuringBackgroundNeverRestorePrivateState() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        model.startImport { throw ImportFailure.unavailableFile }; try await wait { model.flow == .failed }
        XCTAssertEqual(model.errorMessage, ImportFailure.unavailableFile.message); XCTAssertNil(model.image)
        model.startImport { try SyntheticFixture.imageData() }; try await wait { model.flow == .review }
        model.draft = draft(); model.save(asDraft: false); model.suspend()
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        XCTAssertEqual(model.flow, .wallet); XCTAssertNil(model.image); XCTAssertNil(model.selected); XCTAssertFalse(model.saving)
        XCTAssertNil(model.saveConfirmationTitle)
        XCTAssertEqual(model.completionFeedback, 0)
        XCTAssertLessThanOrEqual(model.receipts.count, 1) // An explicit committed save may survive; a queued one is revoked.
        model.suspend()
    }
    func testFiveHundredReceiptsRemainListableWithoutPlaintextThumbnails() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        let extraction = try ReceiptParser.extraction(OCRResult(lines: lines("COSTCO CAD\n2026-10-07\nAPPLE 1.00\nSUBTOTAL 1.00\nTOTAL 1.00"), revision: 3))
        let image = try SyntheticFixture.imageData()
        for _ in 0..<500 { _ = try await store.create(extraction: extraction, originalImage: image, mediaType: "image/png") }
        let start = ContinuousClock.now
        let records = try await store.receipts()
        XCTAssertEqual(records.count, 500)
        XCTAssertLessThan(start.duration(to: .now), .seconds(10))
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        XCTAssertFalse(files.contains { ["jpg", "jpeg", "png", "heic"].contains($0.pathExtension) })
        try await store.purgeAllReceipts(); try await store.close()
    }

    @MainActor func testSceneDeactivationInstallsOpaqueNativeCoverBeforeSnapshot() throws {
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first)
        ReceiptPrivacyCover.hide()
        NotificationCenter.default.post(name: UIScene.willDeactivateNotification, object: window.windowScene)
        XCTAssertTrue(ReceiptPrivacyCover.isCovered)
        XCTAssertNotNil(window.subviews.first { $0.accessibilityIdentifier == "privacyCover" })
        XCTAssertEqual(window.subviews.last?.backgroundColor, .systemGroupedBackground)
        XCTAssertTrue(window.subviews.last?.isOpaque == true)
        ReceiptPrivacyCover.hide()
        XCTAssertFalse(ReceiptPrivacyCover.isCovered)
    }

    @MainActor func testImmediatePaperOpeningWaitsForOriginalAndCannotResurrectAfterReturn() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = try ReceiptStore(directory: dir, keyProvider: Key())
        let extraction = try ReceiptParser.extraction(OCRResult(lines: lines("FICTIONAL SHOP CAD\n2026-10-07\nTEST ITEM 1.00\nSUBTOTAL 1.00\nTOTAL 1.00"), revision: 3))
        _ = try await store.create(extraction: extraction, originalImage: SyntheticFixture.imageData(), mediaType: "image/png")
        try await store.close()
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        let record = try XCTUnwrap(model.receipts.first)
        var openedActions = 0
        model.open(record) { openedActions += 1 }
        XCTAssertEqual(model.flow, .detail); XCTAssertEqual(model.selected?.id, record.id)
        XCTAssertNil(model.image)
        model.edit(); XCTAssertEqual(model.flow, .detail, "Editing must wait for immutable evidence")
        model.backToWallet(); try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(model.flow, .wallet); XCTAssertNil(model.selected); XCTAssertNil(model.image)
        XCTAssertEqual(openedActions, 0)
        model.open(record) { openedActions += 1 }
        try await wait { model.image != nil }
        XCTAssertEqual(openedActions, 1)
        model.edit(); XCTAssertEqual(model.flow, .review)
        model.suspend(); XCTAssertNil(model.selected); XCTAssertNil(model.image)
    }

    @MainActor func testCommittedSaveAndDeleteRemainTruthfulWhenWalletRefreshFails() async throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let model = ReceiptWorkspace(directory: dir, keyProvider: Key())
        model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        model.startImport { try SyntheticFixture.imageData() }; try await wait { model.flow == .review }
        model.draft = draft(); model.failNextListRefresh = true; model.save(asDraft: false)
        try await wait { model.flow == .detail && !model.saving }
        let committedID = try XCTUnwrap(model.selected?.id)
        XCTAssertEqual(model.saveConfirmationTitle, "Receipt saved")
        XCTAssertEqual(model.completionFeedback, 1)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.receipts.map(\.id), [committedID], "A committed receipt is reopenable even before a successful list refresh")
        model.backToWallet(); model.open(try XCTUnwrap(model.receipts.first))
        try await wait { model.flow == .detail && model.image != nil }
        model.edit(); model.draft = draft(); model.draft.merchant = "SYNTHETIC REVISED STORE"
        model.failNextListRefresh = true; model.save(asDraft: false)
        try await wait { model.flow == .detail && !model.saving }
        XCTAssertEqual(model.receipts.count, 1)
        XCTAssertEqual(model.receipts.first?.current.fields.merchant, "SYNTHETIC REVISED STORE")
        XCTAssertEqual(model.receipts.first?.current.id, model.selected?.current.id)
        XCTAssertEqual(model.completionFeedback, 2)
        model.edit(); model.draft = draft(); model.save(asDraft: false)
        try await wait { model.flow == .detail && !model.saving }
        XCTAssertEqual(model.receipts.count, 1); XCTAssertEqual(model.selected?.id, committedID)
        XCTAssertEqual(model.completionFeedback, 3)
        model.edit(); model.save(asDraft: false)
        try await wait { model.flow == .detail && !model.saving }
        XCTAssertEqual(model.completionFeedback, 3)
        XCTAssertNil(model.saveConfirmationTitle, "Unchanged Finish must not replay a save")
        model.failNextListRefresh = true; model.deleteSelected()
        try await wait { model.flow == .wallet && !model.saving }
        XCTAssertNil(model.selected); XCTAssertNil(model.image); XCTAssertNil(model.extraction)
        XCTAssertFalse(model.sourceVisible); XCTAssertTrue(model.receipts.isEmpty)
        XCTAssertEqual(model.completionFeedback, 3)
        model.suspend(); model.activate(protectedDataAvailable: true); try await wait { model.availability == .ready }
        XCTAssertTrue(model.receipts.isEmpty); model.suspend()
    }

}
