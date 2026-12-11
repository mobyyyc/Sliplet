import XCTest

@MainActor final class ReceiptRefundUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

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
