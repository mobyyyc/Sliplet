import XCTest

@MainActor final class WalletReaderMotionUITests: XCTestCase {
    func testOlderLongPaperReturnsFromTheBottom() {
        exerciseReader()
    }

    func testReducedMotionReturnsToTheSamePaper() {
        exerciseReader(extra: ["--t05-reduce-motion"])
    }

    private func exerciseReader(extra: [String] = []) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "long-wallet", "--t05-light", "--search-long-paper"] + extra
        app.launch()
        XCTAssertTrue(app.staticTexts["3 saved"].waitForExistence(timeout: 30))
        let paper = app.buttons["receipt-1"]
        XCTAssertTrue(paper.waitForExistence(timeout: 10))
        for _ in 0..<3 where !paper.isHittable { app.swipeDown() }
        XCTAssertTrue(paper.isHittable)
        let paperFrame = paper.frame
        let expectedMerchant = String(paper.label.split(separator: ",").first ?? "")
        let newest = app.buttons["receipt-2"]
        let newestFrame = newest.frame
        let pocket = app.otherElements["walletPocket"]
        let pocketFrame = pocket.frame
        capture(app, "wallet-before-open")

        paper.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.095)).tap()
        let reader = app.scrollViews["detailScreen"]
        let action = app.buttons["edit"]
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        let merchant = reader.staticTexts["receiptPaperMerchant"]
        XCTAssertTrue(merchant.waitForExistence(timeout: 12))
        XCTAssertEqual(merchant.label, expectedMerchant,
                       "The reader must open the older receipt that was tapped")
        capture(app, "reader-top")

        let total = app.descendants(matching: .any)["receiptPaperTotal"]
        for _ in 0..<12 {
            if total.exists && total.isHittable && total.frame.maxY < action.frame.minY - 10 { break }
            reader.swipeUp(velocity: .fast)
        }
        XCTAssertTrue(total.isHittable)
        XCTAssertLessThan(total.frame.maxY, action.frame.minY - 10)
        capture(app, "reader-bottom")

        app.buttons["back"].tap()
        XCTAssertTrue(paper.waitForExistence(timeout: 10))
        XCTAssertTrue(paper.isHittable)
        XCTAssertEqual(paper.frame.minY, paperFrame.minY, accuracy: 3)
        XCTAssertEqual(paper.frame.minX, paperFrame.minX, accuracy: 3)
        XCTAssertEqual(pocket.frame.minY, pocketFrame.minY, accuracy: 3)
        if newest.isHittable && !newestFrame.isEmpty {
            XCTAssertEqual(newest.frame.minY, newestFrame.minY, accuracy: 3)
        }
        capture(app, "wallet-after-return")
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
