import XCTest

@MainActor final class WalletReaderMotionUITests: XCTestCase {
    func testWalletFinishStudy() {
        continueAfterFailure = false
        let app = XCUIApplication()
        for mode in ["light", "dark"] {
            for finish in ["original", "satin", "pebble"] {
                app.launchArguments = ["--t05-synthetic-preview", "long-wallet", "--t05-\(mode)",
                                       "--search-long-paper", "--wallet-finish", finish]
                app.launch()
                XCTAssertTrue(app.staticTexts["3 saved"].waitForExistence(timeout: 20))
                let paper = app.buttons["receipt-1"]
                XCTAssertTrue(paper.waitForExistence(timeout: 10))
                capture(app, "\(mode)-\(finish)")
                app.terminate()
            }
        }
    }

    func testOlderLongPaperReturnsFromTheBottom() {
        exerciseReader()
    }

    func testReducedMotionReturnsToTheSamePaper() {
        exerciseReader(extra: ["--t05-reduce-motion"])
    }

    func testFirstAndLastPaperReturnToTheirStackInDarkMode() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "long-wallet", "--t05-dark", "--search-long-paper"]
        app.launch()
        XCTAssertTrue(app.staticTexts["3 saved"].waitForExistence(timeout: 30))
        let pocket = app.otherElements["walletPocket"]
        for index in [2, 0] {
            let paper = app.buttons["receipt-\(index)"]
            XCTAssertTrue(paper.waitForExistence(timeout: 10))
            let start = paper.frame
            let leather = pocket.frame
            paper.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.1)).tap()
            let title = app.scrollViews["detailScreen"].staticTexts["receiptPaperMerchant"]
            XCTAssertTrue(title.waitForExistence(timeout: 10))
            XCTAssertTrue(title.isHittable)
            app.buttons["back"].tap()
            XCTAssertTrue(paper.waitForExistence(timeout: 10))
            XCTAssertEqual(start.minY, paper.frame.minY, accuracy: 2)
            XCTAssertEqual(start.midX, paper.frame.midX, accuracy: 2)
            XCTAssertEqual(leather.minY, pocket.frame.minY, accuracy: 2)
        }
    }

    func testScrolledStackKeepsItsAnchorAndPocket() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "many", "--t05-dark", "--t05-white-paper"]
        app.launch()
        XCTAssertTrue(app.staticTexts["30 saved"].waitForExistence(timeout: 40))
        let start = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.3))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.43)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
        let pocket = app.otherElements["walletPocket"]
        let leather = pocket.frame
        let papers = app.buttons.matching(NSPredicate(format: "identifier MATCHES 'receipt-[0-9]+'"))
        let paper = try XCTUnwrap(papers.allElementsBoundByIndex.first {
            $0.isHittable && $0.frame.minY > 170 && $0.frame.minY + 50 < leather.minY
        })
        let before = paper.frame
        let label = paper.label
        paper.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.07)).tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 10))
        app.buttons["back"].tap()
        XCTAssertTrue(paper.waitForExistence(timeout: 10))
        XCTAssertEqual(paper.label, label)
        XCTAssertEqual(paper.frame.minY, before.minY, accuracy: 2)
        XCTAssertEqual(pocket.frame.minY, leather.minY, accuracy: 2)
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
