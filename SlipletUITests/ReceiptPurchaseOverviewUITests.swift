import XCTest

@MainActor final class ReceiptPurchaseOverviewUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testOrganizePurchasesPreview() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p1405-undated"]
        app.launch()
        let open = app.buttons["walletPurchaseOverview"]
        XCTAssertTrue(open.waitForExistence(timeout: 45))
        XCTAssertTrue(app.staticTexts["3 saved"].waitForExistence(timeout: 15))
        open.tap()
        XCTAssertTrue(app.navigationBars["Date unavailable"].waitForExistence(timeout: 10))
        app.navigationBars["Date unavailable"].buttons.firstMatch.tap()
        let link = app.buttons["organizePurchases"]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()
        let period = app.buttons["organizePeriod"]
        XCTAssertTrue(period.waitForExistence(timeout: 10))
        XCTAssertTrue(period.label.contains("Past month"), period.debugDescription)
        period.tap()
        app.buttons["Last 7 days"].tap()
        let toggle = app.switches["organizeUndated"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "1")
        capture(app, "Organization preview")
        let scope = app.buttons["organizeScope"]
        XCTAssertTrue(scope.label.contains("All wallets"), scope.debugDescription)
        scope.tap()
        app.buttons["Current wallet"].tap()
        XCTAssertEqual(toggle.value as? String, "0")
        period.tap()
        app.buttons["Past 6 months"].tap()
        XCTAssertTrue(period.label.contains("Past 6 months"), period.debugDescription)
        app.navigationBars["Organize purchases"].buttons.firstMatch.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 10))
    }

    func testAnnualOverviewLight() {
        checkOverviewCard(dark: false)
    }

    func testAnnualOverviewCard() {
        checkOverviewCard(dark: true)
    }

    private func checkOverviewCard(dark: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--annual-years"] + (dark ? ["--t05-dark"] : ["--t05-light"])
        app.launch()
        let settings = app.buttons["walletSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        XCTAssertFalse(app.buttons["settingsAnnualArchive"].exists)
        app.buttons["Done"].tap()
        app.buttons["walletPurchaseOverview"].tap()
        let card = app.buttons["openAnnualArchive"]
        XCTAssertFalse(app.navigationBars.buttons["openAnnualArchive"].exists)
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        capture(app, dark ? "Annual overview dark" : "Annual overview light")
        card.tap()
        let close = app.buttons["closeAnnualArchive"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
    }

    func testAnnualMonthJumpPreservesFilterThroughSearch() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--annual-years", "--t05-reduce-motion"]
        app.launch()
        let filters = app.buttons["searchFilters"]
        XCTAssertTrue(filters.waitForExistence(timeout: 30))
        filters.tap()
        app.buttons["filterDateMode"].tap()
        app.buttons["Month"].tap()
        app.buttons["searchMonthFilter"].tap()
        app.collectionViews.cells.buttons["February 2024"].tap()
        app.buttons["applySearchFilters"].tap()

        let overview = app.buttons["walletPurchaseOverview"]
        XCTAssertTrue(overview.waitForExistence(timeout: 10))
        overview.tap()
        let archive = app.buttons["openAnnualArchive"]
        XCTAssertTrue(archive.waitForExistence(timeout: 10))
        archive.tap()
        let month = app.buttons["openAnnualMonth"]
        XCTAssertTrue(month.wait(for: \.label, toEqual: "February, 1 receipt", timeout: 10))
        XCTAssertFalse(app.buttons["annualYearPicker"].exists)
        month.tap()
        let jump = app.buttons["annualWalletMonth"]
        XCTAssertTrue(jump.waitForExistence(timeout: 5))
        jump.tap()
        XCTAssertTrue(overview.waitForExistence(timeout: 10))
        app.buttons["receiptSearch"].tap()
        let summary = app.buttons["searchFilterSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertTrue((summary.value as? String)?.contains("February 2024") == true)
        XCTAssertEqual(app.staticTexts["searchResultCount"].label, "1 receipt")
    }

    func testAnnualArchiveSwitchesYearsAndScrubsEmptyMonths() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--annual-years", "--t05-dark"]
        app.launch()
        let entry = app.buttons["walletPurchaseOverview"]
        XCTAssertTrue(entry.waitForExistence(timeout: 60))
        entry.tap()
        let archive = app.buttons["openAnnualArchive"]
        XCTAssertTrue(archive.waitForExistence(timeout: 10))
        archive.tap()
        let month = app.buttons["openAnnualMonth"]
        let picker = app.buttons["annualYearPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        XCTAssertTrue(picker.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        picker.tap()
        let earlier = app.buttons["2024"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 5))
        earlier.tap()
        XCTAssertTrue(month.wait(for: \.label, toEqual: "February, 1 receipt", timeout: 5))
        XCTAssertEqual(app.staticTexts["annualReceiptCount"].label, "1")
        XCTAssertTrue(month.label.contains("February"))
        capture(app, "Annual archive single receipt")
        let rail = app.descendants(matching: .any)["annualMonth"].firstMatch
        rail.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.6)).tap()
        XCTAssertTrue(month.wait(for: \.isEnabled, toEqual: false, timeout: 3))
        XCTAssertTrue(month.label.contains("December"))
        capture(app, "Annual archive empty month")
        let stack = app.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.59))
        stack.press(forDuration: 0.08, thenDragTo: stack.withOffset(CGVector(dx: 142, dy: 0)))
        XCTAssertFalse(month.label.contains("December"))
        rail.coordinate(withNormalizedOffset: CGVector(dx: 0.125, dy: 0.6)).tap()
        XCTAssertTrue(month.wait(for: \.isEnabled, toEqual: true, timeout: 3))
        month.tap()
        let wallet = app.buttons["annualWalletMonth"]
        XCTAssertTrue(wallet.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["February 2024"].exists)
        XCTAssertTrue(app.staticTexts["Net spending"].exists)
        XCTAssertTrue(app.buttons["closeAnnualArchive"].exists)
        capture(app, "Annual month detail")
        app.buttons["closeAnnualMonth"].tap()
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        XCTAssertTrue(month.label.contains("February"))
        XCTAssertEqual(app.staticTexts["annualReceiptCount"].label, "1")
        capture(app, "Annual archive restored")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.51)).tap()
        XCTAssertTrue(wallet.waitForExistence(timeout: 5))
        wallet.tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        XCTAssertFalse(archive.exists)
        XCTAssertTrue(app.buttons["walletSection-2024-02"].waitForExistence(timeout: 5))
        capture(app, "Annual wallet jump")
    }

    func testWalletOpensMonthlyTotalsAndReceiptReturnsToSameMerchant() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--t05-light", "--today-wallet"]
        app.launch()
        let entry = app.buttons["walletSection-today"]
        XCTAssertTrue(entry.waitForExistence(timeout: 60))
        entry.tap()

        let total = app.descendants(matching: .any)["purchaseOverviewTotal-CAD"].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 10))
        XCTAssertTrue(total.label.contains("CAD"))
        capture(app, "purchase-overview-light")
        total.tap()
        let receipt = receiptRows(app).firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 10))
        app.navigationBars["Receipts"].buttons.firstMatch.tap()

        let merchant = app.descendants(matching: .any)["purchaseOverviewMerchant-CAD-SYNTHETIC CORNER"].firstMatch
        XCTAssertTrue(merchant.waitForExistence(timeout: 10))
        merchant.tap()
        XCTAssertTrue(receipt.waitForExistence(timeout: 10))
        receipt.tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["original"].exists)
        app.buttons["back"].tap()

        XCTAssertTrue(app.navigationBars["SYNTHETIC CORNER"].waitForExistence(timeout: 10))
        XCTAssertTrue(receipt.waitForExistence(timeout: 10))
        app.navigationBars["SYNTHETIC CORNER"].buttons.firstMatch.tap()
        XCTAssertTrue(total.waitForExistence(timeout: 10))
        app.buttons["closePurchaseOverview"].tap()

        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        XCTAssertTrue(total.waitForExistence(timeout: 10))

        let month = app.buttons["purchaseOverviewMonth"]
        month.tap()
        let earlierMonth = app.buttons["October 2026"].firstMatch
        XCTAssertTrue(earlierMonth.waitForExistence(timeout: 5))
        earlierMonth.tap()
        XCTAssertEqual(month.value as? String, "October 2026")
    }

    func testDrillDownRestoresAScrolledReceiptInDarkMode() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "many", "--t05-dark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["30 saved"].waitForExistence(timeout: 60))
        let entry = app.buttons["walletPurchaseOverview"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()

        let total = app.buttons["purchaseOverviewTotal-CAD"]
        XCTAssertTrue(total.waitForExistence(timeout: 10))
        total.tap()
        let rows = receiptRows(app)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(rows.count, 3, "Only the receipts included in the total should appear at first")
        XCTAssertTrue(app.staticTexts["purchaseOverviewDrillMonth"].exists)
        let copies = app.buttons["purchaseOverviewCopies"]
        XCTAssertTrue(copies.isHittable)
        copies.tap()
        app.scrollViews["purchaseOverviewReceiptList"].swipeUp()
        guard let target = rows.allElementsBoundByIndex.first(where: {
            $0.label.contains("Duplicate copy") && $0.isHittable && $0.frame.minY > 140 && $0.frame.maxY < 650
        }) else { return XCTFail("Expected a visible duplicate below the initial scroll position") }
        let targetID = target.identifier
        capture(app, "purchase-overview-drilldown-dark")
        target.tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 10))
        app.buttons["back"].tap()
        let restored = app.buttons[targetID]
        XCTAssertTrue(restored.waitForExistence(timeout: 10))
        XCTAssertTrue(restored.isHittable)
    }

    func testUndatedReceiptsRemainReachableAtTheLargestTextSize() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--t05-light", "--t05-large-text", "--t05-reduce-motion", "--p1405-undated"]
        app.launch()
        let entry = app.buttons["walletPurchaseOverview"]
        XCTAssertTrue(entry.waitForExistence(timeout: 60))
        XCTAssertGreaterThanOrEqual(entry.frame.height, 44)
        entry.tap()
        XCTAssertTrue(app.navigationBars["Date unavailable"].waitForExistence(timeout: 10))
        let receipt = receiptRows(app).firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 10))
        XCTAssertTrue(receipt.isHittable)
        XCTAssertGreaterThan(receipt.frame.height, 150, "The sheet must inherit accessibility-size receipt text")
        capture(app, "undated-large-text")
        app.navigationBars["Date unavailable"].buttons.firstMatch.tap()
        let month = app.buttons["purchaseOverviewMonth"]
        XCTAssertTrue(month.waitForExistence(timeout: 10))
        XCTAssertTrue(month.isHittable)
        XCTAssertGreaterThan(month.frame.height, 72, "The selected month should wrap onto its own line")
        capture(app, "overview-large-text")
        let undated = app.buttons["purchaseOverviewUndated"]
        for _ in 0..<4 where !undated.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(undated.isHittable)
        XCTAssertFalse(app.buttons["purchaseOverviewTotal-CAD"].exists)
    }

    func testMixedCurrenciesShowIndependentMerchantShares() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "purchase-history", "--p1801-mixed-prices", "--t05-light"]
        app.launch()
        let entry = app.buttons["walletPurchaseOverview"]
        XCTAssertTrue(entry.waitForExistence(timeout: 30))
        entry.tap()
        for code in ["CAD", "USD"] {
            let total = app.buttons["purchaseOverviewTotal-" + code]
            for _ in 0..<3 where !total.isHittable { app.swipeUp() }
            XCTAssertTrue(total.label.contains(code))
            let merchant = app.buttons["purchaseOverviewMerchant-" + code + "-FICTIONAL HISTORY STORE"]
            XCTAssertTrue(merchant.waitForExistence(timeout: 5))
            XCTAssertTrue(merchant.label.contains("100%"), merchant.label)
        }
        capture(app, "Mixed currencies")
    }

    func testLongMerchantKeepsAmountBesideItsName() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--t05-dark", "--overview-long-merchant"]
        app.launch()
        let entry = app.buttons["walletPurchaseOverview"]
        XCTAssertTrue(entry.waitForExistence(timeout: 30))
        entry.tap()

        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "purchaseOverviewMerchant-CAD-"))
        let shop = rows["purchaseOverviewMerchant-CAD-Shop"]
        let longName = "Fictional Northline Musical Instruments and Recording Equipment Cooperative"
        let merchant = rows["purchaseOverviewMerchant-CAD-" + longName]
        XCTAssertTrue(app.buttons["purchaseOverviewTotal-CAD"].waitForExistence(timeout: 10))
        func reveal(_ row: XCUIElement) {
            for _ in 0..<8 {
                if row.isHittable && row.frame.maxY < app.frame.maxY - 12 { return }
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
                start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            }
            XCTAssertTrue(row.isHittable)
        }
        reveal(shop)
        let shortHeight = shop.frame.height
        reveal(merchant)
        XCTAssertTrue(merchant.label.contains(longName))
        XCTAssertTrue(merchant.label.contains("12.34"))
        XCTAssertLessThan(merchant.frame.height, shortHeight * 1.9,
                          "The long name can gain a line while the amount stays in its own column")
        capture(app, "Merchant amounts aligned")

        merchant.tap()
        XCTAssertTrue(receiptRows(app).firstMatch.waitForExistence(timeout: 10))
    }

    private func receiptRows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "purchaseOverviewReceipt-"))
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
