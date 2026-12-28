import XCTest

@MainActor final class SharedBrowsingControlsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    private func launch(_ dark: Bool = false) -> XCUIApplication {
        let app = XCUIApplication(); app.launchArguments = ["--t05-synthetic-preview", "many", dark ? "--t05-dark" : "--t05-light"]
        app.launch(); XCTAssertTrue(app.staticTexts["30 saved"].waitForExistence(timeout: 60)); return app
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    func testWalletToolbarFiltersResetAndSettingsOffersFeedback() {
        let app = launch()
        XCTAssertTrue(app.buttons["walletSettings"].isHittable)
        XCTAssertTrue(app.buttons["receiptSearch"].isHittable)
        XCTAssertLessThan(app.buttons["receiptSearch"].frame.midX, app.buttons["searchFilters"].frame.midX)
        XCTAssertLessThan(app.buttons["searchFilters"].frame.midX, app.buttons["walletSettings"].frame.midX)
        let dots = app.buttons["browseTitle"]
        XCTAssertTrue(dots.isHittable)
        XCTAssertEqual(dots.frame.midX, app.frame.midX, accuracy: 2)
        XCTAssertGreaterThanOrEqual(dots.frame.height, 44)
        XCTAssertGreaterThanOrEqual(app.buttons["import"].frame.minY - dots.frame.maxY, 12)
        capture(app, "Light wallet page indicator")
        XCTAssertFalse(app.buttons["walletMonths"].exists); XCTAssertFalse(app.buttons["allReceipts"].exists)
        app.buttons["searchFilters"].tap()
        let maximum = app.textFields["filterMaximum"]
        if !maximum.isHittable { app.swipeUp() }
        maximum.tap(); maximum.typeText("0")
        app.buttons["applySearchFilters"].tap()
        XCTAssertTrue(app.staticTexts["No matching receipts"].waitForExistence(timeout: 10))
        capture(app, "shared-wallet-empty-filter")
        app.buttons["Clear filters"].tap(); XCTAssertTrue(app.staticTexts["30 saved"].waitForExistence(timeout: 10))
        app.buttons["walletSettings"].tap()
        XCTAssertTrue(app.switches["hapticFeedbackSetting"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["receiptDisplayMode"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["30 saved"].waitForExistence(timeout: 10))
        capture(app, "wallet-remains-home"); app.terminate()
    }
    func testHapticPreferencePersistsAcrossRelaunch() {
        let app = launch()
        app.buttons["walletSettings"].tap()
        let toggle = app.switches["hapticFeedbackSetting"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "0")

        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light"]
        app.launch()
        let settings = app.buttons["walletSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 25))
        settings.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "1")
    }

    func testReturnReminderSavesWithoutNotificationAndCanBeRemoved() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "detail", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let options = app.buttons["receiptOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["original"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["returnReminderBanner"].exists)
        options.tap()
        app.buttons["openReturnReminder"].tap()
        let notify = app.switches["returnNotifyToggle"]
        XCTAssertTrue(notify.waitForExistence(timeout: 10))
        XCTAssertEqual(notify.value as? String, "1")
        XCTAssertTrue(app.descendants(matching: .any)["returnByDate"].firstMatch.exists)
        notify.coordinate(withNormalizedOffset: .init(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(notify.value as? String, "0")
        app.buttons["saveReturnReminder"].tap()
        let banner = app.buttons["returnReminderBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 10))
        XCTAssertTrue(banner.label.contains("Return by"))

        app.buttons["original"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sourceRaster"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["sourceDone"].tap()
        banner.tap()
        XCTAssertTrue(notify.waitForExistence(timeout: 10))
        XCTAssertEqual(notify.value as? String, "0")
        notify.coordinate(withNormalizedOffset: .init(dx: 0.92, dy: 0.5)).tap()
        app.buttons["saveReturnReminder"].tap()
        let savedDate = app.alerts["Date saved"]
        XCTAssertTrue(savedDate.waitForExistence(timeout: 10))
        savedDate.buttons["Done"].tap()
        XCTAssertTrue(banner.waitForExistence(timeout: 10))
        banner.tap()
        XCTAssertTrue(app.buttons["removeReturnReminder"].waitForExistence(timeout: 10))
        app.buttons["removeReturnReminder"].tap()
        app.buttons["confirmRemoveReturnReminder"].firstMatch.tap()
        XCTAssertTrue(banner.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["original"].isHittable)
    }

    func testReturnDeadlinesOpensOriginalAndRemovesReminderWithoutDeletingReceipt() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "detail", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let options = app.buttons["receiptOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 30))
        options.tap()
        app.buttons["openReturnReminder"].tap()
        let notify = app.switches["returnNotifyToggle"]
        XCTAssertTrue(notify.waitForExistence(timeout: 10))
        notify.coordinate(withNormalizedOffset: .init(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(notify.value as? String, "0")
        app.buttons["saveReturnReminder"].tap()
        XCTAssertTrue(app.buttons["returnReminderBanner"].waitForExistence(timeout: 10))
        app.buttons["back"].tap()

        let wallet = app.buttons["browseTitle"]
        XCTAssertTrue(wallet.waitForExistence(timeout: 10))
        wallet.tap()
        let deadlines = app.buttons["openReturnDeadlines"]
        XCTAssertTrue(deadlines.waitForExistence(timeout: 10))
        deadlines.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "returnDeadlineReceipt-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Upcoming"].exists)
        capture(app, "Return deadlines overview")
        row.tap()

        let original = app.buttons["historyReceiptOriginal"]
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        original.tap()
        XCTAssertTrue(app.descendants(matching: .any)["purchaseOriginalRaster"].firstMatch.waitForExistence(timeout: 10))
        app.navigationBars["Original"].buttons.firstMatch.tap()
        let edit = app.buttons["editReturnDeadline"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        let remove = app.buttons["removeReturnReminder"]
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        remove.tap()
        app.buttons["confirmRemoveReturnReminder"].firstMatch.tap()
        XCTAssertTrue(edit.waitForNonExistence(timeout: 10))
        if original.isHittable { app.navigationBars["Receipt"].buttons.firstMatch.tap() }
        XCTAssertTrue(app.staticTexts["No return deadlines yet"].waitForExistence(timeout: 10))
        app.navigationBars["Return deadlines"].buttons.firstMatch.tap()
        app.navigationBars["Wallets"].buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["3 saved"].waitForExistence(timeout: 10))
    }

    func testReturnCanBeMarkedHandledFromOverviewAndReopened() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "detail", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let options = app.buttons["receiptOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 30))
        options.tap()
        app.buttons["openReturnReminder"].tap()
        let notify = app.switches["returnNotifyToggle"]
        XCTAssertTrue(notify.waitForExistence(timeout: 10))
        notify.coordinate(withNormalizedOffset: .init(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(notify.value as? String, "0")
        app.buttons["saveReturnReminder"].tap()
        XCTAssertTrue(app.buttons["returnReminderBanner"].waitForExistence(timeout: 10))
        app.buttons["back"].tap()
        app.buttons["browseTitle"].tap()
        app.buttons["openReturnDeadlines"].tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "returnDeadlineReceipt-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.swipeLeft(velocity: .slow)
        let action = app.buttons["changeReturnHandled"]
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        action.tap()
        let confirm = app.buttons["confirmReturnHandled"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["No upcoming deadlines"].exists)
        confirm.tap()
        XCTAssertTrue(app.staticTexts["No upcoming deadlines"].waitForExistence(timeout: 10))
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("Handled"))
        capture(app, "Handled return remains accessible")

        row.tap()
        app.buttons["editReturnDeadline"].tap()
        XCTAssertTrue(app.navigationBars["Return details"].waitForExistence(timeout: 10))
        app.buttons["changeReturnHandled"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Return details"].waitForNonExistence(timeout: 10))
        let receiptBack = app.navigationBars["Receipt"].buttons.firstMatch
        if receiptBack.isHittable { receiptBack.tap() }
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("Return by"))

        row.tap()
        let edit = app.buttons["editReturnDeadline"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        XCTAssertTrue(notify.waitForExistence(timeout: 10))
        XCTAssertEqual(notify.value as? String, "0")
        app.navigationBars["Return reminder"].buttons["Cancel"].tap()
    }

    func testSearchKeepsToolbarAndReturnsToMatchingReceipt() {
        let app = launch(true)
        app.buttons["receiptSearch"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        field.typeText("milk\n")
        XCTAssertTrue(app.navigationBars["Search"].buttons.firstMatch.isHittable)
        XCTAssertTrue(app.buttons["searchFilters"].isHittable)
        capture(app, "native-search-destination")
        let match = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'searchMatch-' ")).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 10)); match.tap()
        XCTAssertTrue(app.buttons["back"].waitForExistence(timeout: 10)); app.buttons["back"].tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, "milk")
        XCTAssertFalse(keyboard.exists)
        app.buttons["searchFilters"].tap(); XCTAssertTrue(app.buttons["filterDateMode"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.buttons["filterDateMode"].tap(); app.buttons["Date range"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["filterStartDate"].exists); XCTAssertTrue(app.descendants(matching: .any)["filterEndDate"].exists)
        capture(app, "shared-date-range-filter"); app.buttons["Cancel"].tap(); app.terminate()
    }
    func testEmptySearchIncludesEligibleArchivedReceiptAndRestoresItsResult() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "long-wallet", "--search-long-paper", "--t05-dark"]
        app.launch()
        let paper = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'receipt-' AND label CONTAINS 'SYNTHETIC CORNER'")).firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 30))
        paper.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.10)).tap()
        let options = app.buttons["receiptOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        options.tap()
        app.buttons["Archive receipt"].tap()
        XCTAssertTrue(app.staticTexts["2 saved"].waitForExistence(timeout: 12))

        app.buttons["receiptSearch"].tap()
        let query = app.searchFields.firstMatch
        XCTAssertTrue(query.waitForExistence(timeout: 10))
        query.typeText("no matching item\n")
        let count = app.staticTexts["searchResultCount"]
        XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 10))
        let include = app.buttons["includeArchivedSearchMatches"]
        XCTAssertFalse(include.exists)

        app.buttons["searchFilters"].tap()
        app.buttons["searchMerchantFilter"].tap()
        app.buttons["SYNTHETIC CORNER"].tap()
        app.buttons["applySearchFilters"].tap()
        let summary = app.buttons["searchFilterSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertTrue((summary.value as? String)?.contains("SYNTHETIC CORNER") == true)
        app.buttons["Clear text"].tap()
        query.tap()
        let term = "TEST GROCERY 30"
        query.typeText(term + "\n")
        XCTAssertTrue(include.waitForExistence(timeout: 10))
        XCTAssertTrue(include.isHittable)
        XCTAssertEqual(include.label, "Include archived")
        XCTAssertLessThan(include.frame.height, 80)
        XCTAssertEqual(count.label, "0 receipts")
        capture(app, "archive-search-shortcut")
        include.tap()
        let archiveActive = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "Including archived"), object: summary)
        wait(for: [archiveActive], timeout: 10)
        XCTAssertTrue((summary.value as? String)?.contains("SYNTHETIC CORNER") == true)
        XCTAssertEqual(query.value as? String, term)
        XCTAssertEqual(count.label, "1 receipt")
        XCTAssertFalse(include.exists)

        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'searchMatch-' AND label CONTAINS 'Archived'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let identifier = row.identifier
        let originalY = row.frame.minY
        row.tap()
        let original = app.buttons["original"]
        XCTAssertTrue(original.waitForExistence(timeout: 12))
        original.tap()
        XCTAssertTrue(app.descendants(matching: .any)["sourceRaster"].firstMatch.waitForExistence(timeout: 12))
        let done = app.buttons["sourceDone"]
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 10))
        app.buttons["back"].tap()
        let returned = app.buttons[identifier]
        XCTAssertTrue(returned.waitForExistence(timeout: 10))
        XCTAssertTrue(returned.isHittable)
        XCTAssertEqual(returned.frame.minY, originalY, accuracy: 12)
        XCTAssertEqual(query.value as? String, term)
        XCTAssertTrue((summary.value as? String)?.contains("SYNTHETIC CORNER") == true)
        XCTAssertTrue((summary.value as? String)?.contains("Including archived") == true)
        capture(app, "archived-result-restored")

        summary.tap()
        let archiveFilter = app.buttons["Remove filter: Including archived"]
        XCTAssertTrue(archiveFilter.waitForExistence(timeout: 10))
        archiveFilter.tap()
        XCTAssertTrue(archiveFilter.waitForNonExistence(timeout: 10))
        app.navigationBars["Active filters"].buttons["Done"].tap()
        XCTAssertTrue(include.waitForExistence(timeout: 10))
        XCTAssertEqual(query.value as? String, term)
        XCTAssertTrue((summary.value as? String)?.contains("SYNTHETIC CORNER") == true)
        XCTAssertFalse((summary.value as? String)?.contains("Including archived") == true)
    }

    func testSearchDownwardDragDismissesKeyboardInResultsAndEmptyState() {
        let app = launch()
        app.buttons["receiptSearch"].tap()
        let field = app.searchFields.firstMatch
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        field.typeText("synthetic")
        let count = app.staticTexts["searchResultCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        let topY = count.frame.minY

        let lower = app.coordinate(withNormalizedOffset: .init(dx: 0.48, dy: 0.50))
        let upper = app.coordinate(withNormalizedOffset: .init(dx: 0.48, dy: 0.18))
        upper.press(forDuration: 0.07, thenDragTo: lower, withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 10))
        XCTAssertEqual(field.value as? String, "synthetic")
        XCTAssertEqual(count.frame.minY, topY, accuracy: 4)

        field.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        lower.press(forDuration: 0.07, thenDragTo: upper, withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(keyboard.exists)

        app.buttons["Clear text"].tap()
        field.typeText("no fictional match")
        XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 10))
        upper.press(forDuration: 0.07, thenDragTo: lower, withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 10))
        XCTAssertEqual(field.value as? String, "no fictional match")
        XCTAssertTrue(app.navigationBars["Search"].exists)
    }

    func testSearchEdgeSwipeCancelsShortDragAndClosesWithKeyboardOpen() {
        let app = launch()
        app.buttons["receiptSearch"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let term = "no fictional match"
        field.typeText(term)
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 10))

        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.36))
        let short = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.36))
        edge.press(forDuration: 0.08, thenDragTo: short, withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertEqual(field.value as? String, term)
        XCTAssertTrue(keyboard.exists)

        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.48))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.48))
        middle.press(forDuration: 0.08, thenDragTo: right)
        XCTAssertTrue(field.exists)

        let finish = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.36))
        edge.press(forDuration: 0.01, thenDragTo: finish, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        XCTAssertFalse(keyboard.exists)
        XCTAssertTrue(app.staticTexts["30 saved"].isHittable)
        XCTAssertTrue(app.buttons["import"].isHittable)

        app.buttons["receiptSearch"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertEqual(field.value as? String, "Merchant, item or code")
    }

    func testSearchEdgeSwipeReturnsToWalletWithReduceMotion() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "search", "--t05-dark", "--t05-reduce-motion"]
        app.launch()
        let wallet = app.staticTexts["3 saved"]
        XCTAssertTrue(wallet.waitForExistence(timeout: 30))
        app.buttons["receiptSearch"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.typeText("no fictional match\n")
        XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))

        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.40))
        let finish = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.40))
        edge.press(forDuration: 0.01, thenDragTo: finish, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        XCTAssertTrue(wallet.isHittable)
        XCTAssertEqual(app.buttons["browseTitle"].label, "All Receipts")
    }

    func testTodayIsVisibleInitiallyAndAfterSearchCancel() {
        checkRecentWallet(id: "today", title: "Today", arguments: ["--t05-light", "--today-wallet"])
    }

    func testLatestReplacesTodayWhenThereAreNoSameDayPurchases() {
        checkRecentWallet(id: "latest", title: "Latest", arguments: ["--t05-dark"])
    }

    private func checkRecentWallet(id: String, title: String, arguments: [String]) {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet"] + arguments
        app.launch(); XCTAssertTrue(app.staticTexts["3 saved"].waitForExistence(timeout: 60))
        let recent = app.buttons["walletSection-" + id]
        XCTAssertTrue(recent.waitForExistence(timeout: 15))
        XCTAssertTrue(recent.label.contains(title))
        XCTAssertFalse(app.buttons["walletSection-" + (id == "today" ? "latest" : "today")].exists)
        capture(app, id + "-wallet-initial")
        XCTAssertGreaterThan(recent.frame.minY, 110); XCTAssertLessThan(recent.frame.maxY, app.frame.height - 120)
        let newest = app.buttons["receipt-2"]; XCTAssertTrue(newest.isHittable)
        app.buttons["receiptSearch"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.typeText(id == "latest" ? "synthetic" : "synthetic\n")
        let keyboard = app.keyboards.firstMatch
        if id == "latest" {
            XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        } else {
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        }
        let searchBack = app.navigationBars["Search"].buttons.firstMatch
        XCTAssertTrue(searchBack.isHittable)
        XCTAssertFalse(app.buttons["close"].exists)
        if id == "latest" {
            let clear = app.buttons["Clear text"]
            XCTAssertTrue(clear.isHittable)
            clear.tap()
            XCTAssertTrue(searchBack.isHittable)
            XCTAssertEqual(field.value as? String, "Merchant, item or code")
        }
        searchBack.tap()
        XCTAssertTrue(recent.waitForExistence(timeout: 10))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertGreaterThan(recent.frame.minY, 110); XCTAssertLessThan(recent.frame.maxY, app.frame.height - 120)
        XCTAssertEqual(app.buttons["browseTitle"].label, "All Receipts")
        let pocket = app.otherElements["walletPocket"]
        XCTAssertTrue(pocket.exists)
        XCTAssertTrue(newest.isHittable)
        XCTAssertLessThan(newest.frame.midY, pocket.frame.minY, "The newest receipt should be readable above the pocket")
        XCTAssertGreaterThan(newest.frame.maxY, pocket.frame.minY, "The newest receipt should still be tucked into the pocket")
        capture(app, id + "-wallet-after-search-cancel")
        guard id == "today" else { app.terminate(); return }
        app.buttons["walletSettings"].tap()
        XCTAssertFalse(app.buttons["receiptDisplayMode"].exists)
        XCTAssertTrue(app.switches["hapticFeedbackSetting"].isHittable)
        XCTAssertTrue(app.staticTexts["Preferences"].exists)
        for _ in 0..<6 {
            if app.buttons["walletInformationSetting"].isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(app.buttons["walletInformationSetting"].isHittable)
        capture(app, "settings-information-last"); app.buttons["Done"].tap(); app.terminate()
    }

}
