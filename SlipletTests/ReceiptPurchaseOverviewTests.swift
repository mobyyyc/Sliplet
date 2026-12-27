import SwiftUI
import XCTest
@testable import Sliplet

final class ReceiptPurchaseOverviewTests: XCTestCase {
    private func record(_ value: Int64, image: UInt8, merchant: String = "FICTIONAL MARKET",
                        month: Int? = 10, year: Int = 2026, currency: ReceiptCurrency = .cad, archived: Bool = false,
                        review: ReceiptRevision.Review = .sourceReviewed, reconciles: Bool = true) -> ReceiptRecord {
        let original = SearchFixture.extraction(merchant: merchant, date: month.map { try! ReceiptDate(year: year, month: $0, day: 8) })
        var fields = original.fields
        fields.currency = currency
        fields.items = [fields.items[0]]
        fields.items[0].amount = ReceiptMoney(minorUnits: reconciles ? value : value + 1, currency: currency)
        fields.total = ReceiptMoney(minorUnits: value, currency: currency)
        let time = original.capturedAt
        return ReceiptRecord(id: UUID(), createdAt: time, updatedAt: time, original: original,
                             asset: .init(id: UUID(), mediaType: "image/png", byteCount: 1, sha256: Data(repeating: image, count: 32)),
                             revisions: [.init(id: UUID(), createdAt: time, fields: fields, review: review)],
                             organization: ReceiptOrganization(archived: archived))
    }

    func testOrganizationWindowsUseLocalDaysAcrossMonthEndsAndDST() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Toronto"))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2024-04-01T01:00:00Z"))
        let month = PurchaseOrganizationPreview.Window(.month, now: now, timeZone: zone)
        XCTAssertTrue(try month.contains(ReceiptDate(year: 2024, month: 3, day: 31)))
        XCTAssertTrue(try month.contains(ReceiptDate(year: 2024, month: 3, day: 1)))
        XCTAssertFalse(try month.contains(ReceiptDate(year: 2024, month: 2, day: 29)))
        XCTAssertFalse(try month.contains(ReceiptDate(year: 2024, month: 4, day: 1)))
        let half = PurchaseOrganizationPreview.Window(.halfYear, now: now, timeZone: zone)
        XCTAssertTrue(try half.contains(ReceiptDate(year: 2023, month: 10, day: 1)))
        XCTAssertFalse(try half.contains(ReceiptDate(year: 2023, month: 9, day: 30)))
        let march = try XCTUnwrap(ISO8601DateFormatter().date(from: "2024-03-12T13:00:00Z"))
        let week = PurchaseOrganizationPreview.Window(.week, now: march, timeZone: zone)
        XCTAssertTrue(try week.contains(ReceiptDate(year: 2024, month: 3, day: 6)))
        XCTAssertFalse(try week.contains(ReceiptDate(year: 2024, month: 3, day: 5)))
        XCTAssertEqual(week.end.timeIntervalSince(week.start), 143 * 3600)
    }

    func testOrganizationScopeAndEvidence() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-10T12:00:00Z"))
        let window = PurchaseOrganizationPreview.Window(.week, now: now, timeZone: .gmt)
        let good = record(100, image: 1, archived: true)
        let missing = record(100, image: 2, month: nil, review: .draft)
        var positiveRefund = record(100, image: 3)
        positiveRefund.positiveRefundConfirmed = true
        let base = record(100, image: 4)
        var fields = base.current.fields
        fields.items[0].sourceLineIDs = []
        let unlinked = ReceiptRecord(id: base.id, createdAt: now, updatedAt: now, original: base.original,
                                     asset: base.asset, revisions: [.init(id: UUID(), createdAt: now, fields: fields, review: .finished)])
        let records = [good, good, missing, positiveRefund, unlinked, record(0, image: 5),
                       record(100, image: 6), record(100, image: 6), record(-100, image: 7),
                       record(100, image: 8, review: .draft), record(100, image: 9, month: 9),
                       record(100, image: 10, month: nil, review: .draft, reconciles: false)]
        let preview = PurchaseOrganizationPreview(records: records, window: window, includeUndated: false)
        XCTAssertEqual(preview.selectedReceipts, 8)
        XCTAssertEqual(preview.eligibleReceipts, 1)
        XCTAssertEqual(preview.lines, [PurchaseEvidence(record: good, lineID: good.current.fields.items[0].id)])
        XCTAssertEqual(preview.undated, 2)
        XCTAssertEqual(preview.drafts, 1)
        XCTAssertEqual(preview.refunds, 2)
        XCTAssertEqual(preview.duplicates, 2)
        XCTAssertEqual(preview.nonPurchases, 1)
        XCTAssertEqual(preview.missingEvidence, 1)
        let included = PurchaseOrganizationPreview(records: records, window: window, includeUndated: true)
        XCTAssertEqual(included.selectedReceipts, 10)
        XCTAssertEqual(included.undatedEligible, 1)
        XCTAssertEqual(included.drafts, 2)
        XCTAssertEqual(included.lines.count, 2)
        XCTAssertNil(missing.current.fields.purchaseDate)
    }

    @MainActor func testOrganizationIgnoresTransientFiltersAndDefaultsToAllSaved() {
        let workspace = ReceiptWorkspace()
        workspace.active = true
        var favorite = record(100, image: 1)
        favorite.organization = .init(starred: true)
        workspace.receipts = [favorite, record(200, image: 2), record(300, image: 3, archived: true)]
        workspace.selectWallet(.favorites)
        workspace.applyBrowseFilters(merchant: .all, month: .value("2025-08"), archived: false)
        XCTAssertTrue(workspace.walletReceipts.isEmpty)
        XCTAssertEqual(workspace.organizationRecords(currentWallet: false).count, 3)
        XCTAssertEqual(workspace.organizationRecords(currentWallet: true).map(\.id), [favorite.id])
    }

    @MainActor
    func testOverviewAndMonthReturnRespectWalletAndFilters() async {
        let workspace = ReceiptWorkspace()
        workspace.active = true
        var october = record(100, image: 1)
        var november = record(200, image: 2, month: 11)
        october.organization = .init(starred: true)
        november.organization = .init(starred: true)
        workspace.receipts = [october, november, record(300, image: 3), record(400, image: 4, archived: true)]
        let index = ReceiptOverviewIndex()
        func reload() async {
            await index.load(records: workspace.walletReceipts, revision: workspace.purchaseOverviewRevision)
        }
        await reload()
        XCTAssertEqual(index.overview?.years.first?.total, 3)
        workspace.selectWallet(.favorites)
        await reload()
        XCTAssertEqual(index.overview?.years.first?.total, 2)
        workspace.applyBrowseFilters(merchant: .all, month: .value("2026-10"), archived: false)
        await reload()
        XCTAssertEqual(index.overview?.monthKeys, ["2026-10"])
        XCTAssertEqual(index.overview?.years.first?.total, 1)
        workspace.walletFocus = nil
        workspace.focusWalletMonth("2026-11")
        XCTAssertNil(workspace.walletFocus)
        workspace.focusWalletMonth("2026-10")
        XCTAssertEqual(workspace.walletFocus?.receiptID, october.id)
        XCTAssertEqual(workspace.walletScope, .favorites)
        XCTAssertEqual(workspace.monthFilter, .value("2026-10"))
    }

    @MainActor
    func testCenterFeedbackWaitsForThePaperAndIgnoresJitter() {
        var feedback = ArchiveCenterFeedback()
        XCTAssertFalse(feedback.sample(position: 2, manual: false, time: 0))
        XCTAssertFalse(feedback.sample(position: 2.55, manual: true, time: 0.1))
        XCTAssertFalse(feedback.sample(position: 2.96, manual: true, time: 0.2))
        XCTAssertTrue(feedback.sample(position: 3.04, manual: true, time: 0.22))
        XCTAssertFalse(feedback.sample(position: 2.99, manual: true, time: 0.5))
        XCTAssertFalse(feedback.sample(position: 2.1, manual: true, time: 0.6))
        XCTAssertTrue(feedback.sample(position: 1.95, manual: true, time: 0.61))
    }

    @MainActor
    func testRailAndFastCrossingsDoNotReplayOrPulseOnRestoration() {
        var feedback = ArchiveCenterFeedback()
        XCTAssertFalse(feedback.sample(position: 2, manual: false, time: 0))
        XCTAssertFalse(feedback.sample(position: 8.25, manual: true, time: 0.1))
        XCTAssertTrue(feedback.sample(position: 8, manual: true, time: 0.12))
        XCTAssertFalse(feedback.sample(position: 9, manual: true, time: 0.16))
        XCTAssertFalse(feedback.sample(position: 9, manual: true, time: 0.5))
        XCTAssertFalse(feedback.sample(position: 11, manual: false, time: 1))
        XCTAssertFalse(feedback.sample(position: 11, manual: true, time: 2))
        XCTAssertFalse(feedback.sample(position: 11.25, manual: true, time: 3))
    }

    @MainActor
    func testCenterFeedbackDuringSpringAndReducedMotion() {
        for fps in [60, 120] {
            let motion = ArchiveMotion(4)
            var feedback = ArchiveCenterFeedback()
            XCTAssertFalse(feedback.sample(position: motion.position, manual: motion.userDriven, time: 0))
            motion.drag(translation: 0, reduced: false)
            motion.drag(translation: 0.65, reduced: false)
            motion.release(speed: 0, reduced: false)
            var pulses = 0
            for frame in 1...fps {
                motion.advance(seconds: 1 / CGFloat(fps))
                if feedback.sample(position: motion.position, manual: motion.userDriven,
                                   time: Double(frame) / Double(fps)) {
                    XCTAssertEqual(motion.position, 5, accuracy: 0.02)
                    pulses += 1
                }
            }
            XCTAssertEqual(pulses, 1)
            motion.drag(translation: 0, reduced: true)
            motion.drag(translation: 0.7, reduced: true)
            motion.release(speed: 20, reduced: true)
            XCTAssertTrue(feedback.sample(position: motion.position, manual: motion.userDriven, time: 2))
            motion.place(1)
            XCTAssertFalse(feedback.sample(position: motion.position, manual: motion.userDriven, time: 3))
        }
    }

    @MainActor
    func testFirstDragSampleAnchorsWithoutReplayingCoalescedTravel() {
        let motion = ArchiveMotion(11)
        for anchor: CGFloat in [11, 4.37, 0] {
            motion.place(anchor)
            let first: CGFloat = anchor == 11 ? -0.42 : 0.36
            motion.drag(translation: first, reduced: false)
            XCTAssertEqual(motion.position, anchor)
            XCTAssertFalse(motion.canTapPaper)
            let step: CGFloat = anchor == 11 ? -0.06 : 0.06
            motion.drag(translation: first + step, reduced: false)
            XCTAssertEqual(motion.position, anchor + step, accuracy: 0.0001)
            motion.drag(translation: first, reduced: false)
            XCTAssertEqual(motion.position, anchor, accuracy: 0.0001)
            motion.release(speed: 0, reduced: false)
        }
    }

    @MainActor
    func testArchiveTouchTakesOverVisiblePositionAndReversesImmediately() {
        let motion = ArchiveMotion(4)
        motion.drag(translation: 0, reduced: false)
        motion.drag(translation: 0.28, reduced: false)
        XCTAssertEqual(motion.position, 4.28, accuracy: 0.001)
        motion.release(speed: 21, reduced: false)
        XCTAssertEqual(motion.destination, 7)
        motion.advance(seconds: 0.06)
        let visible = motion.position
        XCTAssertGreaterThan(visible, 4.28)
        XCTAssertLessThan(visible, 7)
        motion.drag(translation: 0, reduced: false)
        XCTAssertFalse(motion.canTapPaper)
        motion.advance(seconds: 0.1)
        XCTAssertEqual(motion.position, visible)
        motion.drag(translation: -0.4, reduced: false)
        XCTAssertEqual(motion.position, visible - 0.4, accuracy: 0.001)
        motion.release(speed: 0, reduced: false)
        XCTAssertEqual(motion.destination, (visible - 0.4).rounded())
    }

    @MainActor
    func testArchiveEdgeResistanceAndReducedMotion() {
        for edge: CGFloat in [0, 11] {
            let direction: CGFloat = edge == 0 ? -1 : 1
            let motion = ArchiveMotion(edge)
            motion.drag(translation: 0, reduced: false)
            motion.drag(translation: direction * 7, reduced: false)
            XCTAssertGreaterThan(abs(motion.position - edge), 0)
            XCTAssertLessThan(abs(motion.position - edge), 0.39)
            XCTAssertEqual(motion.month, Int(edge))
            motion.release(speed: direction * 40, reduced: false)
            for _ in 0..<60 { motion.advance(seconds: 1.0 / 60) }
            XCTAssertEqual(motion.position, edge)
            XCTAssertNil(motion.destination)
            motion.drag(translation: 0, reduced: true)
            motion.drag(translation: -direction * 1.2, reduced: true)
            motion.release(speed: -direction * 40, reduced: true)
            XCTAssertEqual(motion.position, edge - direction)
            XCTAssertNil(motion.destination)
        }
    }

    @MainActor
    func testArchiveCoastMatchesAcrossRefreshRatesAndRailCancelsIt() {
        let slow = ArchiveMotion(9)
        let fast = ArchiveMotion(9)
        slow.release(speed: -24, reduced: false)
        fast.release(speed: -24, reduced: false)
        for _ in 0..<60 {
            slow.advance(seconds: 1.0 / 60)
            fast.advance(seconds: 1.0 / 120)
            fast.advance(seconds: 1.0 / 120)
            XCTAssertEqual(slow.position, fast.position, accuracy: 0.002)
        }
        XCTAssertEqual(fast.position, 6)
        XCTAssertNil(fast.destination)
        fast.release(speed: 100, reduced: false)
        XCTAssertEqual(fast.destination, 10)
        fast.place(2)
        fast.advance(seconds: 0.05)
        XCTAssertEqual(fast.position, 2)
    }

    @MainActor
    func testAnnualCountKeepsTrailingInkInsideItsBounds() throws {
        for total in [3, 23, 88, 284, 1_023, 123_458] {
            let count = AnnualReceiptCount(total: total)
                .dynamicTypeSize(.accessibility5)
                .frame(maxWidth: 272, alignment: .leading)
                .fixedSize(horizontal: true, vertical: true)
            let renderer = ImageRenderer(content: count)
            renderer.scale = 3
            let image = try XCTUnwrap(renderer.cgImage)
            let width = image.width
            let height = image.height
            XCTAssertLessThanOrEqual(width, 272 * 3)
            let mask = try XCTUnwrap(CGContext(data: nil, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            mask.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let pixels = try XCTUnwrap(mask.data).assumingMemoryBound(to: UInt8.self)
            XCTAssertTrue((0..<width * height).contains { pixels[$0 * 4 + 3] > 128 })
            XCTAssertFalse((1...height).contains { pixels[$0 * width * 4 - 1] > 128 }, "Clipped total: \(total)")
        }
    }

    func testAnnualIndexUsesReviewedPurchasesAcrossCurrenciesAndYears() throws {
        let usd = try ReceiptCurrency(code: "USD", minorUnitScale: 2)
        let overview = ReceiptPurchaseOverview(records: [
            record(50, image: 1), record(50, image: 1), record(-5, image: 2, archived: true),
            record(100, image: 3, month: 1, currency: usd),
            record(12, image: 4, merchant: "OTHER", month: 1),
            record(10, image: 5, month: 2, year: 2024), record(11, image: 6, review: .draft),
            record(7, image: 7, month: nil), record(8, image: 8, reconciles: false)
        ])
        XCTAssertEqual(overview.years.map(\.id), [2026, 2024])
        let year = try XCTUnwrap(overview.years.first)
        XCTAssertEqual(year.counts, [2, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0])
        XCTAssertEqual(year.merchantCount, 2)
        XCTAssertEqual(year.total, 4)
        let now = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 6)))
        XCTAssertEqual(year.landingMonth(today: now), 5)
        XCTAssertEqual(overview.years.last?.landingMonth(today: now), 1)
    }

    func testAnnualLayerBudgetIsIndependentOfReceiptVolume() {
        let year = ReceiptPurchaseOverview.Year(id: 2026, counts: [0, 1, 16] + Array(repeating: 100000, count: 9), merchantCount: 1)
        XCTAssertEqual(year.layers(0), 1)
        XCTAssertEqual(year.layers(1), 2)
        XCTAssertEqual(year.layers(2), 5)
        XCTAssertLessThanOrEqual((0..<12).map(year.layers).reduce(0, +), 108)
        XCTAssertEqual(year.total, 900017)
    }

    func testReviewedArchiveRefundMerchantTotalsAndSeparateCurrencies() throws {
        let usd = try ReceiptCurrency(code: "USD", minorUnitScale: 2)
        let purchase = record(1299, image: 1, archived: true)
        let refund = record(-199, image: 2)
        let other = record(450, image: 3, merchant: "FICTIONAL DELI")
        let foreign = record(1300, image: 4, currency: usd)
        let older = record(999, image: 5, month: 9)
        let overview = ReceiptPurchaseOverview(records: [refund, purchase, older, other, foreign])

        XCTAssertEqual(overview.monthKeys, ["2026-10", "2026-09"])
        let cad = try XCTUnwrap(overview.months["2026-10"]?.currencies["CAD"])
        XCTAssertEqual(cad.all.net, Decimal(string: "15.50"))
        XCTAssertEqual(cad.all.count, 3)
        XCTAssertEqual(Set(cad.all.entries.map(\.id)), Set([purchase.id, refund.id, other.id]))
        XCTAssertEqual(cad.merchantsBySpending, ["FICTIONAL MARKET", "FICTIONAL DELI"])
        XCTAssertEqual(cad.merchants["FICTIONAL MARKET"]?.net, Decimal(11))
        XCTAssertEqual(overview.months["2026-10"]?.currencies["USD"]?.all.net, Decimal(13))
        XCTAssertEqual(overview.months["2026-09"]?.currencies["CAD"]?.all.net, Decimal(string: "9.99"))
    }

    func testMerchantSharesUseNetSpendingWithinOneCurrency() throws {
        let usd = try ReceiptCurrency(code: "USD", minorUnitScale: 2)
        let first = record(900, image: 1)
        let second = record(200, image: 2, merchant: "DELI")
        let refund = record(-100, image: 3)
        let foreign = record(800, image: 4, currency: usd)
        func shares(_ receipts: [ReceiptRecord]) throws -> [String: Double] {
            let overview = ReceiptPurchaseOverview(records: receipts)
            return try XCTUnwrap(overview.months["2026-10"]?.currencies["CAD"]).merchantShares
        }
        XCTAssertEqual(try shares([first, record(900, image: 1), second, refund, foreign]), ["FICTIONAL MARKET": 0.8, "DELI": 0.2])
        XCTAssertTrue(try shares([second, refund]).isEmpty)
        XCTAssertTrue(try shares([record(0, image: 5)]).isEmpty)
    }

    func testCopiesCollapseOnlyWhenImageAndReviewedFieldsAgree() throws {
        let first = record(325, image: 1)
        let copy = record(325, image: 1)
        let differentPhoto = record(325, image: 2)
        let conflictingReview = record(425, image: 1)
        let previousMonth = record(325, image: 1, month: 9)
        let overview = ReceiptPurchaseOverview(records: [first, copy, differentPhoto, conflictingReview, previousMonth])
        let summary = try XCTUnwrap(overview.months["2026-10"]?.currencies["CAD"]?.all)
        XCTAssertEqual(summary.net, Decimal(string: "10.75"))
        XCTAssertEqual(summary.count, 3)
        XCTAssertEqual(summary.entries.count, 3)
        XCTAssertEqual(summary.copies.count, 1)
        XCTAssertTrue(summary.entries.allSatisfy { !$0.isDuplicate })
        let excluded = try XCTUnwrap(summary.copies.first)
        XCTAssertTrue([first.id, copy.id].contains(excluded.id))
        XCTAssertEqual(overview.months["2026-09"]?.currencies["CAD"]?.all.count, 1)
    }

    func testDraftsAndMissingDatesStayAccessibleWithoutEnteringTotals() throws {
        let draft = record(500, image: 1, review: .draft)
        let mismatched = record(400, image: 2, reconciles: false)
        let undated = record(700, image: 3, month: nil)
        let overview = ReceiptPurchaseOverview(records: [draft, mismatched, undated])
        let month = try XCTUnwrap(overview.months["2026-10"])
        XCTAssertTrue(overview.years.isEmpty)
        XCTAssertTrue(month.currencies.isEmpty)
        XCTAssertEqual(Set(month.needsReview.map(\.id)), Set([draft.id, mismatched.id]))
        XCTAssertEqual(overview.undated.map(\.id), [undated.id])
    }

    func testPositiveRefundTakesPrecedenceOverItsExactUnconfirmedCopy() throws {
        let purchase = record(1299, image: 1)
        let copy = record(199, image: 2)
        var refund = record(199, image: 2)
        refund.refundLink = .init(purchase: purchase)
        let unresolved = ReceiptPurchaseOverview(records: [purchase, refund])
        XCTAssertEqual(unresolved.months["2026-10"]?.needsReview.map(\.id), [refund.id])

        refund.positiveRefundConfirmed = true
        for records in [[purchase, copy, refund], [purchase, refund, copy]] {
            let overview = ReceiptPurchaseOverview(records: records)
            let summary = try XCTUnwrap(overview.months["2026-10"]?.currencies["CAD"]?.all)
            XCTAssertEqual(summary.net, Decimal(11))
            XCTAssertEqual(overview.years.first?.total, 2)
            XCTAssertEqual(summary.count, 2)
            XCTAssertEqual(summary.copies.map(\.id), [copy.id])
            XCTAssertTrue(summary.entries.contains { $0.id == refund.id })
        }
    }
}
