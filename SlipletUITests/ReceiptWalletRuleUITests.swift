import XCTest

@MainActor
final class ReceiptWalletRuleUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testSaveStoreFilterAsWalletAndRemoveAnAutomaticReceipt() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "search", "--t05-light", "--t05-reduce-motion"]
        app.launch()

        let filter = app.buttons["searchFilters"]
        XCTAssertTrue(filter.waitForExistence(timeout: 15))
        filter.tap()
        let stores = app.buttons["searchMerchantFilter"]
        XCTAssertTrue(stores.waitForExistence(timeout: 10))
        stores.tap()
        app.buttons["FICTIONAL GROVE"].tap()
        let saveFilters = app.buttons["saveFiltersAsWallet"]
        reveal(saveFilters, in: app)
        saveFilters.tap()

        let preview = app.buttons["previewWalletRules"]
        reveal(preview, in: app)
        preview.tap()
        XCTAssertTrue(app.staticTexts["FICTIONAL GROVE"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["FICTIONAL CORNER MART"].exists)
        capture("Preview for automatic wallet", in: app)
        app.navigationBars["Preview changes"].buttons.firstMatch.tap()

        let name = app.textFields["walletName"]
        reveal(name, in: app, upwards: false)
        name.tap()
        name.typeText("Grove")
        app.buttons["saveWallet"].tap()
        let title = app.buttons["browseTitle"]
        let opened = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label == %@", "Grove"), object: title)
        XCTAssertEqual(XCTWaiter.wait(for: [opened], timeout: 12), .completed)
        XCTAssertTrue(app.staticTexts["1 saved"].waitForExistence(timeout: 10))

        app.buttons["receiptSearch"].tap()
        let receipt = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                        "searchReceipt-", "FICTIONAL GROVE")).firstMatch
        reveal(receipt, in: app)
        receipt.tap()
        let options = app.buttons["receiptOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        options.tap()
        app.buttons["addReceiptToWallet"].tap()
        let assignment = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "assignWallet-")).firstMatch
        XCTAssertTrue(assignment.waitForExistence(timeout: 10))
        XCTAssertEqual(assignment.value as? String, "Included")
        assignment.tap()
        XCTAssertEqual(assignment.value as? String, "Not included")
        app.buttons["saveWalletAssignment"].tap()
        XCTAssertTrue(assignment.waitForNonExistence(timeout: 10))
        app.buttons["back"].tap()
        let searchBar = app.navigationBars["Search"]
        XCTAssertTrue(searchBar.waitForExistence(timeout: 10))
        searchBar.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["This wallet is empty"].waitForExistence(timeout: 10))
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, upwards: Bool = true,
                        file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<4 where !element.isHittable {
            if upwards { app.swipeUp() } else { app.swipeDown() }
        }
        XCTAssertTrue(element.isHittable, file: file, line: line)
    }

    private func capture(_ title: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = title
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
