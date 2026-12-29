import XCTest

@MainActor
final class ReceiptSampleUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    #if DEBUG
    func testChineseWalletAndSettings() {
        for (language, sample, settings) in [("zh-Hans", "试用示例收据", "设置"), ("zh-Hant", "試用示例收據", "設定")] {
            let app = XCUIApplication()
            app.launchArguments = ["--t05-synthetic-preview", "empty", "-AppleLanguages", "(\(language))",
                                   "-AppleLocale", language == "zh-Hans" ? "zh_CN" : "zh_TW"]
            app.launch()
            let example = app.buttons["trySampleReceipt"]
            XCTAssertTrue(example.waitForExistence(timeout: 20))
            capture(language + " wallet", in: app)
            XCTAssertEqual(example.label, sample)
            app.buttons["walletSettings"].tap()
            XCTAssertTrue(app.navigationBars[settings].waitForExistence(timeout: 6))
            capture(language + " settings", in: app)
            app.terminate()
        }
    }

    func testFirstLaunchWithOpaqueWalletControlsAtMaximumTextSize() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty", "--t05-opaque",
                               "--t05-contrast", "--t05-large-text", "--t05-reduce-motion"]
        app.launch()
        let capture = app.buttons["import"]
        let wallets = app.buttons["browseTitle"]
        XCTAssertTrue(capture.waitForExistence(timeout: 20))
        // The synthetic store may still be clearing a previous fixture at launch.
        XCTAssertTrue(app.buttons["trySampleReceipt"].waitForExistence(timeout: 15))
        XCTAssertTrue(capture.isHittable)
        XCTAssertTrue(wallets.isHittable)
        XCTAssertGreaterThanOrEqual(wallets.frame.height.rounded(), 44)
        XCTAssertLessThanOrEqual(wallets.frame.maxY, capture.frame.minY)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "First launch with increased contrast and largest text"
        shot.lifetime = .keepAlways
        add(shot)
        let sample = app.buttons["trySampleReceipt"]
        for _ in 0..<3 where !sample.isHittable { app.swipeUp() }
        XCTAssertTrue(sample.isHittable)
        app.terminate()
    }
    #endif

    // Release verification runs on a fresh install. Debug uses the isolated preview store.
    func testFirstLaunchCanReadAndSaveTheBundledSample() throws {
        let app = XCUIApplication()
        #if DEBUG
        app.launchArguments = ["--t05-synthetic-preview", "empty"]
        #endif
        app.launch()
        #if !DEBUG
        if app.buttons.matching(NSPredicate(format: "identifier MATCHES %@", "receipt-[0-9]+")).firstMatch.exists {
            throw XCTSkip("Run the Release sample test on a fresh Sliplet installation.")
        }
        #endif
        let sample = app.buttons["trySampleReceipt"]
        XCTAssertTrue(sample.waitForExistence(timeout: 30), "Run this test on a fresh Sliplet installation.")
        XCTAssertTrue(sample.isHittable)
        XCTAssertTrue(app.buttons["import"].isHittable)
        capture("Empty wallet with sample", in: app)

        sample.tap()
        XCTAssertTrue(app.buttons["saveDraft"].waitForExistence(timeout: 30))
        app.buttons["original"].tap()
        XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10))
        app.buttons["Printed text"].tap()
        XCTAssertTrue(app.staticTexts["SAMPLE CORNER MARKET"].waitForExistence(timeout: 10))
        let disclaimer = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "NOT A PURCHASE")).firstMatch
        if !disclaimer.exists { app.swipeUp() }
        XCTAssertTrue(disclaimer.waitForExistence(timeout: 5))
        app.buttons["sourceDone"].tap()

        let missingMerchant = app.buttons["reviewBlocker"]
        XCTAssertTrue(missingMerchant.waitForExistence(timeout: 10))
        missingMerchant.tap()
        let merchant = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
               "merchantHeaderCandidate", "SAMPLE CORNER MARKET")).firstMatch
        XCTAssertTrue(merchant.waitForExistence(timeout: 10))
        merchant.tap()
        app.buttons["applyFocusedCorrection"].tap()

        let finish = app.buttons["finishSave"]
        XCTAssertTrue(finish.isEnabled, "The sample totals should reconcile on device.")
        capture("On-device sample result before save", in: app)
        finish.tap()
        let detail = app.descendants(matching: .any)["detailScreen"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 15))
        app.buttons["back"].tap()
        XCTAssertTrue(app.staticTexts["1 saved"].waitForExistence(timeout: 10))
        XCTAssertFalse(sample.exists)

        app.terminate()
        #if DEBUG
        app.launchArguments = ["--t05-synthetic-preview", "resume"]
        #endif
        app.launch()
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                        "receipt-", "SAMPLE CORNER MARKET")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 15))
        XCTAssertFalse(sample.exists)
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
