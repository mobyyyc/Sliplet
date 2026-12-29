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
        let delete = app.buttons["storageTrashSelection"]
        XCTAssertFalse(delete.isEnabled)
        rows.element(boundBy: 0).tap()
        XCTAssertEqual(delete.label, "Delete")
        XCTAssertGreaterThanOrEqual(delete.frame.height.rounded(), 44)
        delete.tap()
        XCTAssertTrue(app.alerts["Delete receipt?"].waitForExistence(timeout: 4))
        app.alerts.buttons["Cancel"].tap()
        rows.element(boundBy: 1).tap()
        let selection = XCTAttachment(screenshot: app.screenshot())
        selection.name = "Storage selection"
        selection.lifetime = .keepAlways
        add(selection)
        delete.tap()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertEqual(rows.count, 3)
        delete.tap()
        XCTAssertTrue(app.alerts["Delete 2 receipts?"].waitForExistence(timeout: 4))
        let dialog = XCTAttachment(screenshot: app.screenshot())
        dialog.name = "Storage delete confirmation"
        dialog.lifetime = .keepAlways
        add(dialog)
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 8))
        XCTAssertEqual(rows.count, 1)
        rows.firstMatch.tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 12))
    }
}
