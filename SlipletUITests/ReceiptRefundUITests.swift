import XCTest

@MainActor final class ReceiptRefundUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testPositiveTotalRequiresExplicitRefundConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "refunds", "--p3103-positive-refund", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let menu = app.buttons["receiptOptions"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        menu.tap()
        app.buttons["openRefunds"].tap()
        let picker = app.buttons["chooseRefund"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        picker.tap()
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "refundChoice-"))
        XCTAssertTrue(choices.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(choices.count, 1)
        XCTAssertTrue(choices.firstMatch.label.contains("SYNTHETIC STORE"))

        app.buttons["Positive totals"].tap()
        let positive = choices.matching(NSPredicate(format: "label CONTAINS %@", "SYNTHETIC MARKET")).firstMatch
        XCTAssertTrue(positive.waitForExistence(timeout: 10))
        positive.tap()
        let confirm = app.buttons["confirmLinkRefund"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertEqual(confirm.label, "Confirm refund and link")
        confirm.tap()

        let total = app.descendants(matching: .any)["totalRefunded"].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["CAD 4.50"].exists || total.label.contains("4.50"))
        let linked = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "refundAttachment-")).firstMatch
        linked.tap()
        let original = app.buttons["historyReceiptOriginal"]
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["4.50"].exists)

        app.navigationBars["Receipt"].buttons.firstMatch.tap()
        app.buttons["closeRefunds"].tap()
        menu.tap()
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
        XCTAssertTrue(row.label.contains("Refund recorded"))
        XCTAssertTrue(row.label.contains("4.50"))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Return deadline with recorded refund"
        shot.lifetime = .keepAlways
        add(shot)

        row.tap()
        XCTAssertTrue(app.buttons["historyReceiptOriginal"].waitForExistence(timeout: 10))
        app.buttons["viewReturnRefunds"].tap()
        XCTAssertTrue(linked.waitForExistence(timeout: 10))
        XCTAssertFalse(picker.exists)
        linked.tap()
        XCTAssertTrue(app.staticTexts["4.50"].waitForExistence(timeout: 10))
    }

    func testLinkRefundAndOpenItsOriginal() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "refunds", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let menu = app.buttons["receiptOptions"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        menu.tap()
        app.buttons["openRefunds"].tap()
        let picker = app.buttons["chooseRefund"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        picker.tap()

        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "refundChoice-"))
        let first = choices.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertEqual(choices.count, 2)
        first.tap()
        app.buttons["confirmLinkRefund"].firstMatch.tap()
        let total = app.descendants(matching: .any)["totalRefunded"].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["CAD 4.50"].exists || total.label.contains("4.50"))

        picker.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertEqual(choices.count, 1)
        first.tap()
        app.buttons["confirmLinkRefund"].firstMatch.tap()
        let combined = app.staticTexts["CAD 9.00"]
        XCTAssertTrue(combined.waitForExistence(timeout: 10) || total.label.contains("9.00"))

        let link = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "refundAttachment-")).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Linked refund"; shot.lifetime = .keepAlways; add(shot)
        link.tap()
        let original = app.buttons["historyReceiptOriginal"]
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        original.tap()
        XCTAssertTrue(app.descendants(matching: .any)["purchaseOriginalRaster"].firstMatch.waitForExistence(timeout: 10))
        app.navigationBars["Original"].buttons.firstMatch.tap()
        app.navigationBars["Receipt"].buttons.firstMatch.tap()
        app.buttons["closeRefunds"].tap()
        let banner = app.buttons["refundsBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 10))
        XCTAssertEqual(banner.label, "2 linked refunds")
    }
}
