import XCTest

@MainActor final class Phase11LayoutUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCommonSettingsAppearBeforePrivacyAndAbout() {
        let app = settings(flags: ["--t05-light"])
        let paper = app.buttons["paperAppearanceSetting"]
        let wallet = app.buttons["walletColorSetting"]
        let feedback = app.switches["hapticFeedbackSetting"]
        let ai = app.buttons["aiRecognitionSettings"]
        let lock = app.switches["appLockSetting"]
        let backups = app.buttons["backupSettings"]
        let info = app.buttons["walletInformationSetting"]
        for row in [paper, wallet, feedback, ai, lock, backups] { XCTAssertTrue(row.isHittable) }
        XCTAssertTrue(app.staticTexts["Display & feedback"].exists)
        XCTAssertTrue(app.staticTexts["Receipt reading"].exists)
        XCTAssertTrue(app.staticTexts["Privacy & data"].exists)
        XCTAssertLessThan(paper.frame.midY, wallet.frame.midY)
        XCTAssertLessThan(wallet.frame.midY, feedback.frame.midY)
        XCTAssertLessThan(feedback.frame.midY, ai.frame.midY)
        XCTAssertLessThan(ai.frame.midY, lock.frame.midY)
        XCTAssertLessThan(lock.frame.midY, backups.frame.midY)
        XCTAssertFalse(app.buttons["exportBackup"].exists)
        XCTAssertFalse(app.staticTexts["Swipe left"].exists)
        capture(app, "Settings common controls and grouped privacy")
        reveal(info, in: app)
        XCTAssertGreaterThan(info.frame.midY, backups.frame.midY)
        info.tap()
        XCTAssertTrue(app.navigationBars["Your local wallet"].waitForExistence(timeout: 10))
        let swipeLeft = app.descendants(matching: .any)["walletSwipeLeftInfo"].firstMatch
        let swipeRight = app.descendants(matching: .any)["walletSwipeRightInfo"].firstMatch
        reveal(swipeLeft, in: app)
        XCTAssertTrue(accessibleText(of: swipeLeft).contains("Delete"))
        XCTAssertTrue(accessibleText(of: swipeRight).contains("Archive"))
        app.terminate()
    }

    func testWalletColorCanBeSelectedAtLargeTextSize() {
        let app = settings(flags: ["--t05-dark", "--t05-large-text", "--t05-reduce-motion"])
        let wallet = app.buttons["walletColorSetting"]
        reveal(wallet, in: app)
        wallet.tap()
        XCTAssertTrue(app.navigationBars["Wallet color"].waitForExistence(timeout: 10))
        let ivory = app.buttons["Ivory"].firstMatch
        XCTAssertTrue(ivory.waitForExistence(timeout: 10))
        XCTAssertTrue(ivory.isHittable)
        capture(app, "Wallet color with largest text")
        ivory.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Ivory", "Ivory"), object: wallet)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 10), .completed)
        capture(app, "Appearance settings with largest text")
        app.terminate()
    }

    func testModelIdentityRemainsReadable() {
        let app = settings(flags: ["--t05-large-text", "--t05-reduce-motion", "--p804-ai-settings-fixture"])
        let ai = app.buttons["aiRecognitionSettings"]
        reveal(ai, in: app)
        capture(app, "Settings with largest text in Dark Mode")
        ai.tap()
        let model = app.descendants(matching: .any)["aiCurrentModel"].firstMatch
        XCTAssertTrue(model.waitForExistence(timeout: 10))
        XCTAssertEqual(model.value as? String, "Gemini 3.5 Flash-Lite")
        XCTAssertGreaterThanOrEqual(model.frame.minX, app.frame.minX + 16)
        XCTAssertLessThanOrEqual(model.frame.maxX, app.frame.maxX - 16)
        capture(app, "Readable AI model identity")
        app.terminate()
    }

    private func settings(flags: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet"] + flags
        app.launch()
        let button = app.buttons["walletSettings"]
        XCTAssertTrue(button.waitForExistence(timeout: 30)); button.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        return app
    }

    private func reveal(_ row: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 {
            if row.isHittable && row.frame.midY > app.navigationBars.firstMatch.frame.maxY && row.frame.midY < app.frame.maxY - 45 { return }
            app.swipeUp()
        }
        XCTAssertTrue(row.isHittable)
    }

    private func accessibleText(of row: XCUIElement) -> String {
        [row.label, row.value as? String].compactMap { $0 }.joined(separator: " ")
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

}
