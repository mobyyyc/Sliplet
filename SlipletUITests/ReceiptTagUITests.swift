import XCTest

@MainActor final class ReceiptTagUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCreateReuseAndFilterTagsAcrossWalletAndSearch() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "search", "--start-in-search", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "searchReceipt-"))
        let first = rows.matching(NSPredicate(format: "label CONTAINS %@", "FICTIONAL CORNER MART")).firstMatch
        let second = rows.matching(NSPredicate(format: "label CONTAINS %@", "FICTIONAL GROVE")).firstMatch
        let tagName = "Fictional reimbursement"
        let save = app.buttons["saveReceiptTags"]
        let tagMenu = app.buttons["openReceiptTags"]
        let options = app.buttons["receiptOptions"]

        XCTAssertTrue(first.waitForExistence(timeout: 20))
        first.tap()
        XCTAssertTrue(options.waitForExistence(timeout: 12))
        options.tap()
        tagMenu.tap()
        let name = app.textFields["receiptNewTag"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText(tagName)
        app.navigationBars["Receipt tags"].swipeDown()
        XCTAssertEqual(name.value as? String, tagName)
        app.buttons["addReceiptTag"].tap()
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        app.buttons["back"].tap()

        XCTAssertTrue(second.waitForExistence(timeout: 15))
        second.tap()
        XCTAssertTrue(options.waitForExistence(timeout: 12))
        options.tap()
        tagMenu.tap()
        let reused = app.buttons[tagName]
        XCTAssertTrue(reused.waitForExistence(timeout: 10))
        reused.tap()
        capture(app, "Reuse a receipt tag")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))

        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let filters = app.buttons["searchFilters"]
        XCTAssertTrue(filters.waitForExistence(timeout: 15))
        filters.tap()
        let tagFilter = app.buttons["searchTagFilter"]
        XCTAssertTrue(tagFilter.waitForExistence(timeout: 10))
        tagFilter.tap()
        app.buttons[tagName].tap()
        app.buttons["applySearchFilters"].tap()

        let untagged = app.buttons.matching(NSPredicate(format: "identifier MATCHES %@ AND label CONTAINS %@",
                                                        "receipt-[0-9]+", "FICTIONAL HARBOR")).firstMatch
        XCTAssertFalse(untagged.exists)
        app.buttons["receiptSearch"].tap()
        let count = app.staticTexts["searchResultCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertEqual(count.label, "2 receipts")
        let summary = app.buttons["searchFilterSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertTrue((summary.value as? String)?.contains(tagName) == true)
        capture(app, "Tag filter in Search")
        summary.tap()
        app.buttons["Remove filter: " + tagName].tap()
        XCTAssertEqual(count.label, "3 receipts")
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
