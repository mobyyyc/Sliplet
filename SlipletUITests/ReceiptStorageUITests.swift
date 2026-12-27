import XCTest

@MainActor final class ReceiptStorageUITests: XCTestCase {
    func testStorageSelectionAndReceiptNavigation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--t05-reduce-motion"]
        app.launch()
        let settings = app.buttons["walletSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let storage = app.buttons["storageSettings"]
        XCTAssertTrue(storage.waitForExistence(timeout: 10))
        if !storage.isHittable { app.swipeUp() }
        storage.tap()
        let largest = app.buttons["largestReceipts"]
        XCTAssertTrue(largest.waitForExistence(timeout: 10))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Storage overview"
        attachment.lifetime = .keepAlways
        add(attachment)
        if !largest.isHittable { app.swipeUp() }
        largest.tap()
        let rows = app.buttons.matching(identifier: "storageReceipt")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(rows.count, 3)
        app.buttons["Select"].tap()
        rows.element(boundBy: 0).tap()
        rows.element(boundBy: 1).tap()
        app.buttons["storageTrashSelection"].tap()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertEqual(rows.count, 3)
        app.buttons["storageTrashSelection"].tap()
        app.alerts.buttons["Move"].tap()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 8))
        XCTAssertEqual(rows.count, 1)
        rows.firstMatch.tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 12))
    }
}
