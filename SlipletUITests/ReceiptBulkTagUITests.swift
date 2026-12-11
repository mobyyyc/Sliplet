import XCTest

@MainActor final class ReceiptBulkTagUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testSelectByReceiptAndApplyTagsToTwoSearchResults() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "search", "--start-in-search", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 25))
        field.tap()
        field.typeText("0\n")

        let matches = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "searchMatch-"))
        let corner = matches.matching(NSPredicate(format: "label CONTAINS %@", "FICTIONAL CORNER MART"))
        let grove = matches.matching(NSPredicate(format: "label CONTAINS %@", "FICTIONAL GROVE")).firstMatch
        let select = app.buttons["selectSearchReceipts"]
        XCTAssertTrue(corner.element(boundBy: 1).waitForExistence(timeout: 12))
        XCTAssertTrue(select.waitForExistence(timeout: 8))
        select.tap()

        let selectAll = app.buttons["selectAllSearchReceipts"]
        XCTAssertTrue(selectAll.waitForExistence(timeout: 10))
        XCTAssertTrue(field.waitForNonExistence(timeout: 8))
        let first = corner.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertEqual(corner.count, 1, "Selection presents one row per receipt")
        XCTAssertTrue(first.label.contains("Receipt total") && first.label.contains("3.23"), first.label)
        first.tap()
        XCTAssertTrue(app.navigationBars["1 selected"].exists)
        XCTAssertTrue(first.isSelected)
        first.tap()
        XCTAssertTrue(app.navigationBars["Select receipts"].exists)
        XCTAssertFalse(first.isSelected)

        selectAll.tap()
        XCTAssertTrue(app.navigationBars["3 selected"].exists)
        selectAll.tap()
        XCTAssertTrue(app.navigationBars["Select receipts"].exists)
        first.tap()
        for _ in 0..<3 {
            if grove.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(grove.isHittable)
        grove.tap()
        XCTAssertTrue(app.navigationBars["2 selected"].exists)
        capture(app, name: "Two selected receipts")

        app.buttons["organizeSearchSelection"].tap()
        app.buttons["addTagsToSearchSelection"].tap()
        XCTAssertTrue(app.staticTexts["2 receipts selected"].waitForExistence(timeout: 8))
        let name = app.textFields["receiptNewTag"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        name.tap()
        name.typeText("Fictional batch")
        let apply = app.buttons["saveReceiptTags"]
        apply.tap()
        XCTAssertTrue(apply.waitForNonExistence(timeout: 10))
        XCTAssertTrue(select.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["organizeSearchSelection"].exists)

        app.buttons["searchFilters"].tap()
        app.buttons["searchTagFilter"].tap()
        app.buttons["Fictional batch"].tap()
        app.buttons["applySearchFilters"].tap()
        let count = app.staticTexts["searchResultCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertEqual(count.label, "2 receipts")
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
