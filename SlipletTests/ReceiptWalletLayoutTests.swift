import XCTest
@testable import Sliplet

final class ReceiptWalletLayoutTests: XCTestCase {
    private static func residentMB() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.resident_size / 1048576 : 0
    }

    @MainActor func testSyntheticWalletScale() {
        for count in [100, 500, 2000, 10000] {
            autoreleasepool {
                let base = SearchFixture.record()
                let records = (0..<count).map { i in
                    var fields = base.current.fields
                    fields.merchant = "Sample store \(i % 41)"
                    let time = base.createdAt.addingTimeInterval(Double(i))
                    let hash = withUnsafeBytes(of: i.littleEndian) { Data($0) } + Data(repeating: 0, count: 24)
                    return ReceiptRecord(id: UUID(), createdAt: time, updatedAt: time, original: base.original,
                        asset: .init(id: UUID(), mediaType: "image/png", byteCount: 1, sha256: hash),
                        revisions: [.init(id: UUID(), createdAt: time, fields: fields, review: .sourceReviewed)])
                }
                let workspace = ReceiptWorkspace()
                let start = CFAbsoluteTimeGetCurrent()
                workspace.receipts = records
                let ready = CFAbsoluteTimeGetCurrent()
                let results = workspace.searchIndex.results(query: "milk")
                let searched = CFAbsoluteTimeGetCurrent()
                let overview = ReceiptPurchaseOverview(records: records)
                let indexed = CFAbsoluteTimeGetCurrent()
                let layout = workspace.walletLayout
                var peak = 0
                for step in 0..<1000 {
                    let top = CGFloat(step) * layout.lastOffset / 1000
                    peak = max(peak, layout.visibleIndices(lower: top, upper: top + 900).count)
                }
                let end = CFAbsoluteTimeGetCurrent()
                XCTAssertEqual(results.count, count)
                XCTAssertEqual(layout.receiptIDs.count, count)
                XCTAssertEqual(overview.years.first?.total, count)
                XCTAssertLessThan(peak, 32)
                print("P43_SCALE", count, [ready-start, searched-ready, indexed-searched, end-indexed].map { Int($0 * 1000) }, peak, Self.residentMB())
            }
        }
    }

    func testMonthBoundariesAndMissingDatesKeepEveryIdentityInOrder() {
        let months: [String?] = [nil, nil, "2025-12", "2026-01", "2026-01", "2026-11"]
        let entries = months.map { (id: UUID(), month: $0) }
        let layout = ReceiptWalletLayout(entries: entries)
        XCTAssertEqual(layout.receiptIDs, entries.map(\.id))
        XCTAssertEqual(layout.sections.map(\.id), ["undated", "2025-12", "2026-01", "2026-11"])
        XCTAssertEqual(layout.sections.map(\.indices), [0..<2, 2..<3, 3..<5, 5..<6])
        XCTAssertEqual(layout.latestDatedIndex, 5)
        for index in entries.indices {
            XCTAssertEqual(layout.indexByID[entries[index].id], index)
            XCTAssertTrue(layout.sections[layout.sectionIndices[index]].indices.contains(index))
            if index > 0 {
                let gap = layout.offsets[index] - layout.offsets[index - 1]
                let monthSpacing = months[index] == months[index - 1] ? 0 : ReceiptWalletLayout.monthGap
                XCTAssertEqual(gap, ReceiptWalletLayout.pitch + monthSpacing)
            }
        }
        XCTAssertEqual(layout.sections.first?.title, "Date unavailable")
        XCTAssertEqual(ReceiptWalletLayout().visibleIndices(lower: -100, upper: 100), 0..<0)
        XCTAssertNil(ReceiptWalletLayout(entries: [(UUID(), nil)]).latestDatedIndex)
    }
    func testSectionFeedbackFiresAtTheProjectionPeakInBothDirections() {
        for recent in ["today", "latest"] {
            let layout = ReceiptWalletLayout(entries: [(UUID(), "2025-12"), (UUID(), "2025-12"),
                                                       (UUID(), "2026-01"), (UUID(), recent)])
            for elastic in [true, false] {
                let plain = ReceiptWalletPlainLayout(grouped: layout, paperHeight: 260, headingHeight: 50)
                let curve = ReceiptStackProjection(viewportHeight: 700, readingY: 210, anchor: 370)
                let header = elastic ? ReceiptWalletLayout.headingHeight : plain.headingHeight
                let drift: CGFloat = elastic ? -16 : 0
                let pull: CGFloat = elastic ? 18 : 0
                let centerShift = drift - header / 2
                let feedbackY = elastic ? curve.sectionFeedbackY(headingCenterShift: centerShift, endPull: pull) : curve.readingY

                func logicalY(forCenter center: CGFloat) -> CGFloat {
                    elastic ? curve.logicalPosition(center - centerShift + pull) - pull : center - centerShift
                }
                if elastic {
                    let peak = logicalY(forCenter: feedbackY) + pull
                    func travel(at y: CGFloat) -> CGFloat { curve.position(y + 1) - curve.position(y - 1) }
                    XCTAssertEqual(curve.position(peak), curve.readingY, accuracy: 0.001)
                    XCTAssertGreaterThan(travel(at: peak), travel(at: peak - 80))
                    XCTAssertGreaterThan(travel(at: peak), travel(at: peak + 80))
                    XCTAssertLessThan(feedbackY, curve.anchor)
                }

                func offset(_ section: ReceiptWalletLayout.Section) -> CGFloat {
                    let index = section.indices.lowerBound
                    return elastic ? layout.offsets[index] : plain.offset(index)
                }
                for boundary in layout.sections {
                    var cursor = ReceiptWalletSectionCursor()
                    func sample(_ delta: CGFloat, user: Bool = true, layout currentLayout: ReceiptWalletLayout? = nil) -> Bool {
                        let baseY = logicalY(forCenter: feedbackY + delta) - offset(boundary)
                        return cursor.update(in: currentLayout ?? layout, readingY: feedbackY, userScrolling: user) { section in
                            let paper = baseY + offset(section)
                            return (elastic ? curve.displayedPosition(paper, endPull: pull) : paper) + centerShift
                        }
                    }
                    XCTAssertFalse(sample(24, user: false))
                    XCTAssertFalse(sample(0.5))
                    XCTAssertTrue(sample(-0.5), "The first tick should not wait for the heading to leave the center")
                    XCTAssertFalse(sample(0.5), "Small reversals must not retrigger")
                    XCTAssertFalse(sample(-0.5))
                    XCTAssertFalse(sample(-16))
                    XCTAssertTrue(sample(0.5))
                    XCTAssertFalse(sample(-24, user: false), "Programmatic repositioning does not tick")
                    XCTAssertFalse(sample(-24, layout: ReceiptWalletLayout()), "Regrouping does not tick")
                }
            }
        }
    }

    func testWalletDepthScalesBothAxesWithoutMovingTheTopCenter() {
        let curve = ReceiptStackProjection(viewportHeight: 700, readingY: 215, anchor: 380)
        let topInset: CGFloat = 70
        let paperHeight: CGFloat = 190
        func scale(at y: CGFloat) -> CGFloat {
            curve.paperScale(at: y, topInset: topInset, paperHeight: paperHeight)
        }

        let exitY = -topInset - paperHeight * 0.82
        XCTAssertEqual(scale(at: -topInset), 0.94, accuracy: 0.001)
        XCTAssertEqual(scale(at: -topInset - 0.01), scale(at: -topInset + 0.01), accuracy: 0.001)
        XCTAssertLessThan(scale(at: -topInset - 90), scale(at: -topInset - 30))
        XCTAssertEqual(scale(at: exitY), 0.82, accuracy: 0.001)
        XCTAssertEqual(scale(at: exitY - 100), scale(at: exitY), accuracy: 0.001)
        XCTAssertEqual(exitY + paperHeight * scale(at: exitY), -topInset, accuracy: 0.001)
        XCTAssertGreaterThan(exitY + 10 + paperHeight * scale(at: exitY + 10), -topInset)
        XCTAssertEqual(scale(at: curve.readingY), 1, accuracy: 0.001)
        XCTAssertEqual(scale(at: 455), 1, accuracy: 0.001)

        var previous: CGFloat = 0
        for height in stride(from: exitY, to: curve.readingY, by: 10) {
            let factor = scale(at: height)
            let frame = CGRect(x: 30, y: height, width: 333, height: paperHeight)
            let pose = ReceiptWalletPaperPose(frame: frame, scale: factor, tilt: 0.4)
            XCTAssertGreaterThanOrEqual(factor, previous)
            XCTAssertEqual(pose.scaledFrame.minY, frame.minY, accuracy: 0.001)
            XCTAssertEqual(pose.scaledFrame.midX, frame.midX, accuracy: 0.001)
            XCTAssertEqual(pose.scaledFrame.width / pose.scaledFrame.height, frame.width / frame.height, accuracy: 0.001)
            let shifted = pose.offsetBy(dx: 14, dy: -20)
            XCTAssertEqual(shifted.scaledFrame.width, pose.scaledFrame.width, accuracy: 0.001)
            XCTAssertEqual(shifted.scaledFrame.minY, pose.scaledFrame.minY - 20, accuracy: 0.001)
            XCTAssertEqual(shifted.tilt, pose.tilt, accuracy: 0.001)
            previous = factor
        }
    }

    func testProjectedVisibilityAndMonthJumpRemainBoundedAtThousandReceipts() {
        let entries = (0..<1000).map { (id: UUID(), month: String(format: "%04d-%02d", 2020 + $0 / 120, ($0 / 10) % 12 + 1)) }
        let layout = ReceiptWalletLayout(entries: entries)
        for height: CGFloat in [440, 656, 820] {
            let curve = ReceiptStackProjection(viewportHeight: height, readingY: height / 3, anchor: height - 332)
            for section in layout.sections {
                let base = curve.logicalPosition(curve.readingY) - layout.offsets[section.indices.lowerBound]
                XCTAssertEqual(curve.position(base + layout.offsets[section.indices.lowerBound]), curve.readingY, accuracy: 0.001)
            }
            for scroll: CGFloat in stride(from: -layout.height, through: 1000, by: 111) {
                let visible = layout.visibleIndices(lower: curve.logicalPosition(-300) - scroll,
                                                    upper: curve.logicalPosition(height + 100) - scroll)
                XCTAssertLessThanOrEqual(visible.count, 36)
                // Compare binary selection to independently sampled screen-space visibility.
                for index in stride(from: 0, to: 1000, by: 7) {
                    let top = curve.position(scroll + layout.offsets[index])
                    if top >= -300 && top < height + 100 { XCTAssertTrue(visible.contains(index)) }
                }
            }
        }
    }
    func testSeparatedGeometryPreservesExactOffsetsWithoutLazyEstimates() {
        let grouped = ReceiptWalletLayout(entries: (0..<1000).map { (UUID(), String(format: "2026-%02d", $0 / 100 + 1)) })
        for height: CGFloat in [244, 400, 620] {
            let plain = ReceiptWalletPlainLayout(grouped: grouped, paperHeight: height, headingHeight: 80)
            for index in [0, 99, 100, 499, 999] {
                let offset = plain.offset(index)
                XCTAssertEqual(plain.lowerBound(offset), index)
                let origin: CGFloat = 180
                let scroll = offset - origin
                XCTAssertEqual(plain.offset(index) - scroll, origin, accuracy: 0.001)
                let visible = plain.visibleIndices(lower: scroll, upper: scroll + 820)
                XCTAssertTrue(visible.contains(index)); XCTAssertLessThanOrEqual(visible.count, 6)
            }
            XCTAssertEqual(plain.offset(100) - plain.offset(99), height + 16 + 112)
        }
    }
    @MainActor func testCommittedReceiptChangesRebuildCachedGroupsAndExcludeArchive() {
        let workspace = ReceiptWorkspace()
        func record(_ base: ReceiptRecord, date: ReceiptDate?) -> ReceiptRecord {
            var fields = base.current.fields; fields.purchaseDate = date
            return ReceiptRecord(id: base.id, createdAt: base.createdAt, updatedAt: base.updatedAt,
                original: base.original, asset: base.asset,
                revisions: [.init(id: UUID(), createdAt: base.createdAt, fields: fields, review: .draft)])
        }
        var first = record(SearchFixture.record(), date: try! ReceiptDate(year: 2025, month: 12, day: 1))
        let second = record(SearchFixture.record(), date: nil)
        workspace.receipts = [first, second]
        XCTAssertEqual(workspace.walletLayout.sections.map(\.id), ["undated", "latest"])
        first = record(first, date: try! ReceiptDate(year: 2026, month: 1, day: 1))
        workspace.receipts = [first, second]
        XCTAssertEqual(workspace.walletLayout.sections.map(\.id), ["undated", "latest"])
        XCTAssertEqual(workspace.walletLayout.indexByID[first.id], 1)
        first.organization = ReceiptOrganization(archived: true, starred: false)
        workspace.receipts = [first, second]
        XCTAssertEqual(workspace.walletLayout.sections.map(\.id), ["latest"])
        XCTAssertEqual(workspace.walletLayout.receiptIDs, [second.id])
    }
    @MainActor func testWalletPreviewTracksReviewEditsAndOrganizationChanges() throws {
        let workspace = ReceiptWorkspace()
        let original = SearchFixture.record()
        workspace.receipts = [original]
        let finished = try XCTUnwrap(workspace.walletPreviews[original.id])
        XCTAssertTrue(finished.isComplete)
        XCTAssertTrue(workspace.activeSavedDrafts.isEmpty)

        var draft = original
        draft.organization = ReceiptOrganization(archived: false, starred: true)
        workspace.receipts = [draft]
        XCTAssertTrue(try XCTUnwrap(workspace.walletPreviews[draft.id]).accessibilitySummary.contains("Starred"))

        var fields = original.original.fields
        fields.merchant = "UPDATED FICTIONAL STORE"
        let revision = ReceiptRevision(id: UUID(), createdAt: original.updatedAt, fields: fields, review: .draft)
        draft = ReceiptRecord(id: original.id, createdAt: original.createdAt, updatedAt: original.updatedAt,
            original: original.original, asset: original.asset, revisions: original.revisions + [revision],
            organization: draft.organization)
        workspace.receipts = [draft]
        let updated = try XCTUnwrap(workspace.walletPreviews[draft.id])
        XCTAssertFalse(updated.isComplete)
        XCTAssertEqual(updated.merchant, "UPDATED FICTIONAL STORE")
        XCTAssertEqual(updated.total, "CAD 6.00")
        XCTAssertEqual(updated.items.map(\.id), fields.items.prefix(2).map(\.id))
        XCTAssertTrue(updated.accessibilitySummary.contains("Needs review"))
        XCTAssertEqual(workspace.activeSavedDrafts.map(\.id), [draft.id])

        draft.organization = ReceiptOrganization(archived: true, starred: true)
        workspace.receipts = [draft]
        XCTAssertEqual(workspace.walletPreviews[draft.id], updated)
        XCTAssertTrue(workspace.activeSavedDrafts.isEmpty)

        workspace.receipts = []
        XCTAssertTrue(workspace.walletPreviews.isEmpty)
    }

    private func dated(_ date: ReceiptDate) -> ReceiptRecord {
        let base = SearchFixture.record(); var fields = base.current.fields; fields.purchaseDate = date
        return ReceiptRecord(id: base.id, createdAt: base.createdAt, updatedAt: base.updatedAt, original: base.original, asset: base.asset,
            revisions: [.init(id: UUID(), createdAt: base.createdAt, fields: fields, review: .draft)])
    }
    func testTodayUsesTheSameSectionGeometryAndLeavesEarlierPurchasesInTheirMonth() throws {
        let today = try ReceiptDate(year: 2026, month: 11, day: 18)
        let records = [dated(try ReceiptDate(year: 2026, month: 10, day: 1)), dated(try ReceiptDate(year: 2026, month: 11, day: 1)), dated(today), dated(today)]
        let layout = ReceiptWalletLayout(records: records, today: today)
        XCTAssertEqual(layout.sections.map(\.id), ["2026-10", "2026-11", "today"])
        XCTAssertEqual(layout.sections.last?.title, "Today"); XCTAssertEqual(layout.sections.last?.count, 2)
        XCTAssertEqual(layout.offsets[2] - layout.offsets[1], ReceiptWalletLayout.pitch + ReceiptWalletLayout.monthGap)
        let snapshot = ReceiptBrowsingSnapshot(results: ReceiptSearchIndex(records).results(query: ""), today: today)
        XCTAssertEqual(snapshot.sections.map(\.id), ["today", "2026-11", "2026-10"])
        XCTAssertEqual(snapshot.sections[1].rows.count, 1)
        let tomorrow = try ReceiptDate(year: 2026, month: 11, day: 19)
        let next = ReceiptWalletLayout(records: records, today: tomorrow)
        XCTAssertFalse(next.sections.contains { $0.id == "today" })
        XCTAssertEqual(next.sections.map(\.id), ["2026-10", "2026-11", "latest"])
        XCTAssertEqual(next.sections.last?.title, "Latest")
        XCTAssertEqual(next.sections.last?.count, 2)
        XCTAssertEqual(next.sections[1].count, 1)
        let nextList = ReceiptBrowsingSnapshot(results: ReceiptSearchIndex(records).results(query: ""), today: tomorrow)
        XCTAssertEqual(nextList.sections.first?.title, "Latest")
        XCTAssertEqual(Set(nextList.sections[0].rows.map(\.record.id)), Set(records.suffix(2).map(\.id)))
        XCTAssertEqual(Set(nextList.sections.flatMap(\.rows).map(\.record.id)).count, records.count)
    }
    @MainActor func testSearchReturnKeepsWalletPositionAndFutureDatesCannotDuplicateTodayMonthSections() throws {
        let today = ReceiptBrowsingPeriod.today()
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .autoupdatingCurrent
        let future = ReceiptBrowsingPeriod.today(now: calendar.date(byAdding: .day, value: 1, to: Date())!)
        let model = ReceiptWorkspace(); let current = dated(today)
        model.receipts = [dated(future), current, dated(try ReceiptDate(year: 2025, month: 1, day: 1))]
        XCTAssertEqual(model.walletReceipts.last?.id, current.id)
        XCTAssertEqual(Set(model.walletLayout.sections.map(\.id)).count, model.walletLayout.sections.count)
        model.searching = true; model.searchQuery = "unrecognized zebra"
        XCTAssertEqual(model.browsing.receiptCount, 0)
        XCTAssertEqual(model.walletReceipts.last?.id, current.id)
        model.walletScrollOffset = 450; model.walletAnchorID = current.id
        model.walletFocus = ReceiptWalletFocus(receiptID: current.id, y: 140)
        model.endSearch()
        XCTAssertFalse(model.searching); XCTAssertEqual(model.searchQuery, "")
        XCTAssertEqual(model.walletScrollOffset, 450); XCTAssertEqual(model.walletFocus?.receiptID, current.id)
        XCTAssertEqual(model.walletAnchorID, current.id)
        XCTAssertNil(model.browseAnchor)
        XCTAssertEqual(model.walletLayout.sections.last?.title, "Today")
    }

}
