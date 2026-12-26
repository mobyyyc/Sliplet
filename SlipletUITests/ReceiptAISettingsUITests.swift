import XCTest

@MainActor final class ReceiptAISettingsUITests: XCTestCase {
    func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 {
            if element.exists, element.isHittable, element.frame.midY < app.frame.maxY - 90, element.frame.midY > app.frame.minY + 120 { return }
            if element.exists && element.frame.midY < app.frame.minY + 120 { app.swipeDown() } else { app.swipeUp() }
        }
    }
    func testFictionalConnectionConsentAndDisconnect() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p804-ai-settings-fixture"]
        app.launch()
        let settings = app.buttons["walletSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20)); settings.tap()
        let ai = app.buttons["aiRecognitionSettings"]
        XCTAssertTrue(ai.waitForExistence(timeout: 5)); ai.tap()
        let provider = app.buttons["aiProvider"]
        XCTAssertTrue(provider.waitForExistence(timeout: 5))
        for (name, model) in [("OpenAI", "GPT-5 mini"), ("Claude", "Claude Haiku 4.5"), ("Gemini", "Gemini 3.5 Flash-Lite")] {
            provider.tap()
            app.buttons[name].firstMatch.tap()
            let preview = XCTAttachment(screenshot: app.screenshot())
            preview.name = name
            preview.lifetime = .keepAlways
            add(preview)
            XCTAssertEqual(app.descendants(matching: .any)["aiCurrentModel"].firstMatch.value as? String, model)
        }
        let connect = app.buttons["connectGemini"]
        XCTAssertTrue(connect.waitForExistence(timeout: 5))
        let field = app.secureTextFields["geminiAPIKey"]
        XCTAssertFalse(field.exists)
        connect.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let verify = app.buttons["verifyAIConnection"]
        XCTAssertFalse(verify.isEnabled)
        field.tap(); field.typeText("FICTIONAL_UI_TEST_KEY_NOT_REAL\n")
        reveal(verify, in: app); verify.tap()

        let turnOn = app.buttons["turnOnAIRecognition"]
        XCTAssertTrue(turnOn.waitForExistence(timeout: 10))
        let management = app.buttons["manageAIConnection"].firstMatch
        XCTAssertTrue(management.exists)
        XCTAssertFalse(app.buttons["disconnectAI"].exists)
        turnOn.tap()
        let agree = app.buttons["agreeAndEnableAI"]
        XCTAssertTrue(agree.waitForExistence(timeout: 5)); agree.tap()
        let enable = app.switches["enableAIRecognition"]
        XCTAssertTrue(enable.waitForExistence(timeout: 5))
        XCTAssertEqual(enable.value as? String, "1")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Fictional AI Settings"; shot.lifetime = .keepAlways; add(shot)

        management.tap()
        let model = app.buttons["aiModelName"]
        XCTAssertTrue(model.waitForExistence(timeout: 5))
        reveal(model, in: app); model.tap()
        app.buttons["Gemini 3.6 Flash"].firstMatch.tap()
        XCTAssertTrue(verify.waitForExistence(timeout: 5))
        XCTAssertFalse(enable.exists); XCTAssertFalse(field.exists)
        verify.tap()
        XCTAssertTrue(turnOn.waitForExistence(timeout: 10)); turnOn.tap()
        XCTAssertTrue(enable.waitForExistence(timeout: 5))
        XCTAssertFalse(agree.exists)

        management.tap()
        let disconnect = app.buttons["disconnectAI"]; reveal(disconnect, in: app); disconnect.tap()
        app.buttons["Remove key from this device"].firstMatch.tap()
        XCTAssertTrue(connect.waitForExistence(timeout: 5))
    }
}

extension ReceiptAISettingsUITests {
    func testCustomServerSetup() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p804-ai-settings-fixture"]
        app.launch()
        let settings = app.buttons["walletSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        app.buttons["aiRecognitionSettings"].tap()
        let picker = app.buttons["aiProvider"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        app.buttons["Custom"].firstMatch.tap()
        app.buttons["connectGemini"].tap()
        let address = app.textFields["customAPIAddress"]
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        address.tap()
        address.typeText("https://example.invalid/v1")
        let model = app.textFields["customModelName"]
        model.tap()
        model.typeText("vision-test")
        let key = app.secureTextFields["geminiAPIKey"]
        key.tap()
        key.typeText("FICTIONAL_UI_TEST_KEY_NOT_REAL\n")
        let verify = app.buttons["verifyAIConnection"]
        reveal(verify, in: app)
        verify.tap()
        XCTAssertTrue(app.buttons["turnOnAIRecognition"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.descendants(matching: .any)["aiCurrentModel"].firstMatch.value as? String, "vision-test")
        XCTAssertTrue(app.staticTexts["https://example.invalid/v1/chat/completions"].exists)
        XCTAssertTrue(app.staticTexts["aiConnectionPassed"].exists)
    }
}

extension ReceiptAISettingsUITests {
    func testReaderChoiceForOnePhoto() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture"]
        app.launch()
        let start = app.buttons["uploadFixture"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()
        let readers = app.buttons["photoReaderMenu"]
        XCTAssertTrue(readers.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(app.buttons["readLocal"].frame.midY, app.buttons["previewAI"].frame.midY)
        XCTAssertFalse(app.buttons["sendReceiptAI"].exists)
        readers.tap()
        app.buttons["Gemini 3.5 Flash-Lite"].firstMatch.tap()
        let cloud = app.buttons["previewAI"]
        XCTAssertTrue(cloud.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(cloud.frame.midY, app.buttons["readLocal"].frame.midY)
        readers.tap()
        app.buttons["On device"].firstMatch.tap()
        XCTAssertGreaterThan(app.buttons["readLocal"].frame.midY, cloud.frame.midY)
        XCTAssertFalse(app.buttons["sendReceiptAI"].exists)
    }
}
