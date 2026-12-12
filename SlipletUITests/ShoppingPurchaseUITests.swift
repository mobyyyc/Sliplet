import XCTest

@MainActor final class ShoppingPurchaseUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launchSearch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty"]
        app.launch()
        XCTAssertTrue(app.staticTexts["A place for your receipts"].waitForExistence(timeout: 30))
        app.terminate()

        app.launchArguments = ["--t05-synthetic-preview", "purchase-history", "--t05-light", "--p1801-mixed-prices"]
        app.launch()
        XCTAssertTrue(app.staticTexts["3 saved"].waitForExistence(timeout: 30))
        app.buttons["receiptSearch"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.typeText("test item\n")
        XCTAssertTrue(app.staticTexts["3 receipts"].waitForExistence(timeout: 10))
        return app
    }

    private func result(_ date: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "searchMatch-", date)).firstMatch
    }

    private func sourceKey(for result: XCUIElement) -> String {
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        return String(result.identifier.dropFirst("searchMatch-".count))
    }

    private func addFromSearch(_ result: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.press(forDuration: 0.65)
        let entry = app.buttons["Add to Shopping List"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        XCTAssertTrue(app.navigationBars["Shopping List"].waitForExistence(timeout: 10))
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSearchPurchaseShortcutsPreserveMatchAndQuery() {
        let app = launchSearch()
        let row = result("Oct 6, 2026", in: app)
        let key = sourceKey(for: row)
        row.press(forDuration: 0.7)
        app.buttons["Purchase history"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Purchase history"].waitForExistence(timeout: 10))
        app.buttons["closePurchaseHistory"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, "test item")
        row.tap()
        let add = app.buttons["searchBuyAgain"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        XCTAssertTrue(add.isHittable)
        XCTAssertGreaterThanOrEqual(add.frame.height, 44)
        add.tap()
        XCTAssertTrue(app.buttons["shoppingPurchaseReference-" + key].waitForExistence(timeout: 10))
        app.buttons["closeShoppingList"].tap()
        XCTAssertTrue(app.buttons["searchPurchaseHistory"].waitForExistence(timeout: 10))
    }

    func testSearchSplitAndReturnOpenTheSelectedReceipt() {
        let app = launchSearch()
        let row = result("Oct 6, 2026", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 0.7)
        app.buttons["Split receipt"].firstMatch.tap()
        XCTAssertTrue(app.buttons["splitDone"].waitForExistence(timeout: 10))
        app.buttons["splitDone"].tap()
        let reminder = app.buttons["detailSetReturn"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 10))
        XCTAssertTrue(reminder.isHittable)
        XCTAssertGreaterThanOrEqual(reminder.frame.height, 44)
        reminder.tap()
        XCTAssertTrue(app.switches["returnNotifyToggle"].waitForExistence(timeout: 10))
        app.buttons["Cancel"].tap()
        app.buttons["back"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 0.7)
        app.buttons["Set return reminder"].firstMatch.tap()
        XCTAssertTrue(app.switches["returnNotifyToggle"].waitForExistence(timeout: 10))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["searchPurchaseHistory"].waitForExistence(timeout: 10))
    }

    func testWeightedSearchMatchLinksBackAndFindsExistingCheckedItem() {
        let app = launchSearch()
        let date = "Oct 6, 2026"
        let searchResult = result(date, in: app)
        let key = sourceKey(for: searchResult)
        addFromSearch(searchResult, in: app)
        let link = app.buttons["shoppingPurchaseReference-" + key]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        XCTAssertTrue(link.isHittable)
        XCTAssertTrue(link.label.contains("6.17 / kg"), link.label)
        XCTAssertTrue(link.label.contains(date), link.label)
        capture(app, "Shopping List linked weighted purchase")
        let item = app.buttons["shoppingItem-" + key]
        XCTAssertTrue(item.label.contains("TEST ITEM"))
        item.tap()
        let checked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Checked'"), object: item)
        XCTAssertEqual(XCTWaiter.wait(for: [checked], timeout: 10), .completed)
        link.tap()
        let highlighted = app.descendants(matching: .any)["historyHighlightedPurchase"].firstMatch
        XCTAssertTrue(highlighted.waitForExistence(timeout: 10))
        XCTAssertTrue(highlighted.isHittable)
        XCTAssertTrue(highlighted.label.contains("TEST ITEM"), highlighted.label)
        let receiptBar = app.navigationBars.containing(.button, identifier: "historyReceiptOriginal").firstMatch
        XCTAssertTrue(receiptBar.waitForExistence(timeout: 10))
        app.buttons["historyReceiptOriginal"].tap()
        XCTAssertTrue(app.images["purchaseOriginalRaster"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        receiptBar.buttons.firstMatch.tap()
        app.buttons["closeShoppingList"].tap()
        XCTAssertTrue(searchResult.waitForExistence(timeout: 10))
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, "test item")
        searchResult.tap()
        let line = app.scrollViews["detailScreen"].buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'paperLine-' AND value == 'Search match'")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        line.tap()
        let add = app.buttons["addPurchaseToShoppingList"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        if !add.isHittable { app.swipeUp() }
        XCTAssertTrue(add.isHittable)
        capture(app, "Shopping List action in line details")
        add.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        XCTAssertTrue(link.isHittable)
        XCTAssertEqual(app.buttons.matching(identifier: "shoppingPurchaseReference-" + key).count, 1)
        XCTAssertEqual(item.value as? String, "Checked")
        XCTAssertEqual(app.buttons["editShoppingItem-" + key].value as? String, "Quantity 1")
        app.buttons["closeShoppingList"].tap()
        XCTAssertTrue(app.navigationBars["Line details"].waitForExistence(timeout: 10))
    }

    func testMissingPriceStaysAbsentAndDeletedReceiptLeavesShoppingItem() {
        let app = launchSearch()
        let date = "Oct 5, 2026"
        let searchResult = result(date, in: app)
        let key = sourceKey(for: searchResult)
        addFromSearch(searchResult, in: app)
        let link = app.buttons["shoppingPurchaseReference-" + key]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        XCTAssertFalse(link.label.contains("Previously"), link.label)
        XCTAssertFalse(link.label.contains("12.34"), link.label)
        app.buttons["closeShoppingList"].tap()
        XCTAssertTrue(searchResult.waitForExistence(timeout: 10))
        searchResult.tap()
        let options = app.buttons["receiptOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        options.tap()
        app.buttons["delete"].tap()
        app.buttons["Delete receipt and original"].tap()
        XCTAssertTrue(searchResult.waitForNonExistence(timeout: 10))
        app.navigationBars["Search"].buttons.firstMatch.tap()
        let open = app.buttons["openShoppingList"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let unavailable = app.descendants(matching: .any)["shoppingPurchaseUnavailable-" + key].firstMatch
        XCTAssertTrue(unavailable.waitForExistence(timeout: 10))
        XCTAssertFalse(link.exists)
        XCTAssertTrue(app.buttons["shoppingItem-" + key].label.contains("TEST ITEM"))
    }
}
