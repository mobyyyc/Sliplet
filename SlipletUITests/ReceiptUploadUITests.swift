import XCTest

@MainActor final class ReceiptUploadUITests: XCTestCase {
    func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 {
            if element.exists {
                if ["sendReceiptAI", "reviewUpload", "readLocal", "previewAI", "applyImportCrop"].contains(element.identifier), element.isHittable { return }
                if element.isHittable && element.frame.midY < app.frame.maxY - 75 && element.frame.midY > app.frame.minY + 120 { return }
                if element.frame.midY < app.frame.minY + 120 { app.swipeDown(); continue }
            }
            app.swipeUp()
        }
    }
    func testKeepPhotoForLaterResumesAtPhotoAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture"]
        app.launch()
        XCTAssertTrue(app.buttons["uploadFixture"].waitForExistence(timeout: 20))
        app.buttons["uploadFixture"].tap()
        let keep = app.buttons["keepPhotoForLater"]
        XCTAssertTrue(keep.waitForExistence(timeout: 10))
        XCTAssertTrue(keep.isHittable)
        keep.tap()
        let resume = app.buttons["resumePendingImport"]
        XCTAssertTrue(resume.waitForExistence(timeout: 12))
        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--p805-upload-fixture"]
        app.launch()
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        resume.tap()
        XCTAssertTrue(app.buttons["readLocal"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["previewAI"].exists)
        XCTAssertFalse(app.buttons["sendReceiptAI"].exists)
    }

    func testInterruptedImportCanResumeAfterAppSwitchAndRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture"]
        app.launch()
        // Start with the baseline wallet even when another case has already saved this import fixture.
        XCTAssertTrue(app.staticTexts["3 saved"].waitForExistence(timeout: 25))
        let resume = app.buttons["resumePendingImport"]
        for id in ["uploadFixture", "previewAI", "reviewUpload"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 15))
            if id == "previewAI" { reveal(button, in: app) }
            button.tap()
        }
        let consent = app.switches["uploadConsent"]
        reveal(consent, in: app)
        consent.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let send = app.buttons["sendReceiptAI"]
        XCTAssertTrue(send.isEnabled)

        XCUIDevice.shared.press(.home); app.activate()
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        resume.tap()
        let review = app.buttons["reviewUpload"]
        XCTAssertTrue(review.waitForExistence(timeout: 15))
        XCTAssertTrue(app.images["uploadImage"].waitForExistence(timeout: 15))

        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--p805-upload-fixture"]
        app.launch()
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        resume.tap()
        XCTAssertTrue(review.waitForExistence(timeout: 15))
        review.tap()
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        XCTAssertFalse(send.isEnabled)
        XCTAssertTrue(app.buttons["finalUploadPreview"].exists)
        app.terminate(); app.launch()
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        app.buttons["pendingImportOptions"].tap()
        app.buttons["discardPendingImport"].tap()
        app.buttons["discardPendingImportConfirm"].firstMatch.tap()
        XCTAssertTrue(resume.waitForNonExistence(timeout: 10))
    }

    func testUnfinishedImportPhotoPickerCancellationReplacementAndDiscard() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["3 saved"].waitForExistence(timeout: 25))
        let start = app.buttons["uploadFixture"]
        XCTAssertTrue(start.waitForExistence(timeout: 15)); start.tap()
        let adjustment = app.buttons["readLocal"]
        XCTAssertTrue(adjustment.waitForExistence(timeout: 10))
        let resume = app.buttons["resumePendingImport"]
        let options = app.buttons["pendingImportOptions"]

        func returnToWallet() {
            XCUIDevice.shared.press(.home)
            app.activate()
            XCTAssertTrue(resume.waitForExistence(timeout: 15))
        }

        func openPhotoLibrary() -> XCUIElement {
            options.tap()
            let choose = app.buttons["Choose another photo"]
            XCTAssertTrue(choose.waitForExistence(timeout: 5)); choose.tap()
            let photos = app.buttons["Photo library"]
            XCTAssertTrue(photos.waitForExistence(timeout: 5)); photos.tap()
            // At the largest system text size, the first-use Photos notice can fill the picker.
            if app.staticTexts["Private Access to Photos"].firstMatch.waitForExistence(timeout: 2) {
                app.buttons["Close"].firstMatch.tap()
            }
            let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,' AND label CONTAINS '2036'")).firstMatch
            XCTAssertTrue(photo.waitForExistence(timeout: 15), "Load the dated synthetic fixture into Simulator Photos first")
            return photo
        }

        returnToWallet()
        XCTAssertTrue(resume.isHittable)
        XCTAssertTrue(options.isHittable)
        XCTAssertGreaterThanOrEqual(options.frame.height, 44)
        XCTAssertLessThanOrEqual(resume.frame.maxX, options.frame.minX)
        let wallet = XCTAttachment(screenshot: app.screenshot())
        wallet.name = "Unfinished import actions"; wallet.lifetime = .keepAlways; add(wallet)
        _ = openPhotoLibrary()
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 10)); resume.tap()
        XCTAssertTrue(adjustment.waitForExistence(timeout: 10))

        returnToWallet()
        openPhotoLibrary().tap()
        let confirm = app.alerts["Replace unfinished import?"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 15))
        let confirmation = XCTAttachment(screenshot: app.screenshot())
        confirmation.name = "Confirm fictional photo replacement"; confirmation.lifetime = .keepAlways; add(confirmation)
        confirm.buttons["Keep current import"].tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 10)); resume.tap()
        XCTAssertTrue(adjustment.waitForExistence(timeout: 10))

        returnToWallet()
        openPhotoLibrary().tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 15))
        confirm.buttons["Replace import"].tap()
        XCTAssertTrue(adjustment.waitForExistence(timeout: 10))
        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--p805-upload-fixture"]
        app.launch()
        XCTAssertTrue(resume.waitForExistence(timeout: 15)); resume.tap()
        XCTAssertTrue(adjustment.waitForExistence(timeout: 10))

        returnToWallet()
        options.tap()
        app.buttons["discardPendingImport"].tap()
        app.buttons["discardPendingImportConfirm"].firstMatch.tap()
        let normalImport = app.buttons["import"]
        XCTAssertTrue(normalImport.waitForExistence(timeout: 10)); normalImport.tap()
        XCTAssertTrue(app.buttons["Photo library"].waitForExistence(timeout: 5))
    }

    func testPreviewRedactionConsentAndFictionalSend() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture"]
        app.launch()
        let start = app.buttons["uploadFixture"]; XCTAssertTrue(start.waitForExistence(timeout: 20)); start.tap()
        let local = app.buttons["readLocal"]; XCTAssertTrue(local.waitForExistence(timeout: 5))
        app.buttons["previewAI"].tap()
        let review = app.buttons["reviewUpload"]; XCTAssertTrue(review.waitForExistence(timeout: 10))
        XCTAssertTrue(app.images["uploadImage"].waitForExistence(timeout: 5))
        try app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/sliplet-p805-editor.png"))
        let draw = app.buttons["drawCovers"]; draw.tap()
        let image = app.images["uploadImage"]
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)).press(forDuration: 0.1, thenDragTo: image.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.32)))
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.isEnabled); undo.tap(); XCTAssertFalse(undo.isEnabled)
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)).press(forDuration: 0.1, thenDragTo: image.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.32)))
        review.tap()
        XCTAssertTrue(app.buttons["finalUploadPreview"].waitForExistence(timeout: 5))
        app.buttons["finalUploadPreview"].tap()
        app.buttons["Done"].tap()
        let send = app.buttons["sendReceiptAI"]; reveal(send, in: app); XCTAssertFalse(send.isEnabled)
        let consent = app.switches["uploadConsent"]; reveal(consent, in: app)
        consent.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        reveal(send, in: app); XCTAssertTrue(send.isEnabled)
        let edit = app.buttons["Edit hidden areas"]; reveal(edit, in: app); edit.tap()
        review.tap(); reveal(send, in: app); XCTAssertFalse(send.isEnabled)
        reveal(consent, in: app); consent.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        reveal(send, in: app)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Fictional upload consent"; shot.lifetime = .keepAlways; add(shot)
        try app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/sliplet-p805-preview.png"))
        send.tap()
        XCTAssertTrue(app.buttons["saveDraft"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["finishSave"].isEnabled)
    }
    func testAISettingsFromImportKeepsPreparedPhotoAndCover() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture", "--t05-light"]
        app.launch()
        let start = app.buttons["uploadFixture"]
        XCTAssertTrue(start.waitForExistence(timeout: 20)); start.tap()
        app.buttons["rotateImportPhoto"].tap()
        let ai = app.buttons["previewAI"]
        XCTAssertTrue(ai.waitForExistence(timeout: 10)); ai.tap()
        let review = app.buttons["reviewUpload"]
        XCTAssertTrue(review.waitForExistence(timeout: 10))
        let image = app.images["uploadImage"]
        XCTAssertTrue(image.waitForExistence(timeout: 10))
        let imageFrame = image.frame
        app.buttons["drawCovers"].tap()
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2)).press(forDuration: 0.1,
            thenDragTo: image.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.4)))
        XCTAssertTrue(app.buttons["Undo"].isEnabled)
        app.buttons["back"].tap()
        let settings = app.buttons["importAISettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5)); settings.tap()
        XCTAssertTrue(app.switches["enableAIRecognition"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(ai.waitForExistence(timeout: 5)); ai.tap()
        XCTAssertTrue(image.waitForExistence(timeout: 10))
        XCTAssertEqual(image.frame.size, imageFrame.size)
        XCTAssertTrue(app.buttons["Undo"].isEnabled)
        review.tap()
        XCTAssertTrue(app.buttons["finalUploadPreview"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sendReceiptAI"].isEnabled)
    }

    func testDisconnectedAIOffersSetupAndKeepsOnDeviceAvailable() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture",
                               "--import-ai-disconnected-fixture", "--t05-light"]
        app.launch()
        let start = app.buttons["uploadFixture"]
        XCTAssertTrue(start.waitForExistence(timeout: 20)); start.tap()
        let setup = app.buttons["importAISettings"]
        let next = app.buttons["readLocal"]
        XCTAssertTrue(setup.waitForExistence(timeout: 5))
        XCTAssertTrue(setup.label.contains("Connect Gemini"))
        XCTAssertFalse(app.buttons["previewAI"].exists)
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(next.isEnabled)
        setup.tap()
        XCTAssertTrue(app.buttons["connectGemini"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "Read on device")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "AI setup beside on-device reading"; shot.lifetime = .keepAlways; add(shot)
        next.tap()
        XCTAssertTrue(app.buttons["saveDraft"].waitForExistence(timeout: 30))
    }

    func testLightPreviewSurvivesOriginalSheet() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture", "--t05-light"]
        app.launch()
        XCTAssertTrue(app.buttons["uploadFixture"].waitForExistence(timeout: 20)); app.buttons["uploadFixture"].tap()
        XCTAssertTrue(app.buttons["previewAI"].waitForExistence(timeout: 5)); app.buttons["previewAI"].tap()
        XCTAssertTrue(app.images["uploadImage"].waitForExistence(timeout: 10))
        app.buttons["original"].tap()
        XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 5)); app.buttons["sourceDone"].tap()
        XCTAssertTrue(app.images["uploadImage"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["reviewUpload"].isEnabled)
        try app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/sliplet-p806-light.png"))
    }
    func testAccessibilityTextKeepsBottomControlsWithinScreen() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture", "--t05-large-text"]
        app.launch()
        XCTAssertTrue(app.buttons["uploadFixture"].waitForExistence(timeout: 20)); app.buttons["uploadFixture"].tap()
        let ai = app.buttons["previewAI"]; XCTAssertTrue(ai.waitForExistence(timeout: 5)); reveal(ai, in: app); ai.tap()
        let review = app.buttons["reviewUpload"]; XCTAssertTrue(review.waitForExistence(timeout: 10))
        let draw = app.buttons["drawCovers"]
        XCTAssertTrue(draw.isHittable); XCTAssertTrue(review.isHittable)
        for button in [draw, review] {
            XCTAssertGreaterThanOrEqual(button.frame.minX, app.frame.minX)
            XCTAssertLessThanOrEqual(button.frame.maxX, app.frame.maxX)
        }
        XCTAssertLessThanOrEqual(draw.frame.maxY, review.frame.minY)
        try app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/sliplet-p806-large.png"))
    }

}

extension ReceiptUploadUITests {
    private func sendAuditFixture(_ scenario: String, flags: [String] = ["--t05-light"]) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture", scenario] + flags
        app.launch()
        for id in ["uploadFixture", "previewAI", "reviewUpload"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 20), "\(id) should be available")
            if id == "previewAI" { reveal(button, in: app) }
            button.tap()
        }
        let consent = app.switches["uploadConsent"]
        reveal(consent, in: app)
        consent.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let send = app.buttons["sendReceiptAI"]
        reveal(send, in: app)
        XCTAssertTrue(send.isEnabled)
        send.tap()
        return app
    }

    func testDiscountsAppearAtTheirConfirmedScope() {
        let app = sendAuditFixture("--linked-discounts-fixture")
        let paper = app.scrollViews["paperReview"]
        XCTAssertTrue(paper.waitForExistence(timeout: 10))
        func line(_ text: String) -> XCUIElement {
            paper.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paperLine-' AND label CONTAINS %@", text)).firstMatch
        }
        let item = line("FICTIONAL APPLES")
        let linked = line("-0.20")
        let basket = line("-0.10")
        let unclear = line("-0.05")
        let subtotal = paper.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Subtotal'")).firstMatch
        XCTAssertTrue(linked.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(linked.frame.midY, item.frame.midY)
        XCTAssertLessThan(linked.frame.midY, unclear.frame.midY)
        XCTAssertLessThan(unclear.frame.midY, subtotal.frame.midY)
        XCTAssertGreaterThan(basket.frame.midY, subtotal.frame.midY)
        linked.tap()
        XCTAssertTrue(app.buttons["discountScope"].waitForExistence(timeout: 5))
    }

    func testCleanReviewWithoutEditingFields() {
        let app = sendAuditFixture("--p901-clean-read")
        XCTAssertTrue(app.buttons["saveDraft"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.scrollViews["paperReview"].exists)
        XCTAssertFalse(app.switches["sourceCheck"].exists)
        XCTAssertFalse(app.buttons["reviewBlocker"].exists)
        XCTAssertTrue(app.scrollViews["paperReview"].staticTexts["receiptPaperMerchant"].isHittable)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Clean receipt · light"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertTrue(app.buttons["original"].isHittable)
        XCTAssertTrue(app.buttons["finishSave"].isEnabled)
        app.buttons["finishSave"].tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 10))
    }

    func testFictionalReviewTimeToSave() {
        for missing in [false, true] {
            let app = missing
                ? sendAuditFixture("--p902-long-read", flags: ["--t05-dark", "--p1702-missing-last-amount"])
                : sendAuditFixture("--p901-clean-read")
            XCTAssertTrue(app.scrollViews["paperReview"].waitForExistence(timeout: 12))
            let start = ContinuousClock.now
            var corrections = 0
            let blocker = app.buttons["reviewBlocker"]
            XCTAssertEqual(blocker.exists, missing)
            if missing {
                XCTAssertTrue(blocker.label.contains("FICTIONAL ITEM 36"))
                blocker.tap()
                let amount = app.textFields["focusedLineAmount"]
                XCTAssertTrue(amount.waitForExistence(timeout: 10))
                reveal(amount, in: app)
                amount.tap()
                amount.typeText("1.00")
                app.buttons["applyFocusedCorrection"].tap()
                XCTAssertTrue(blocker.waitForNonExistence(timeout: 10))
                corrections += 1
            }
            let finish = app.buttons["finishSave"]
            XCTAssertTrue(finish.isEnabled)
            finish.tap()
            XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 12))
            print("Fictional review: corrections=\(corrections), time to detail=\(start.duration(to: .now))")
            app.terminate()
        }
    }

    func testPartialReadMarksMissingFieldsDirectlyOnThePaper() {
        let app = sendAuditFixture("--p2303-missing-header-and-total", flags: ["--t05-dark"])
        let paper = app.scrollViews["paperReview"]
        XCTAssertTrue(paper.waitForExistence(timeout: 12))
        let blocker = app.buttons["reviewBlocker"]
        XCTAssertTrue(blocker.label.contains("Merchant"))
        let more = app.buttons["otherRequiredFixes"]
        XCTAssertTrue(more.exists)
        more.tap()
        let fixes = app.buttons.matching(identifier: "reviewAdditionalFix")
        XCTAssertTrue(fixes.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(fixes.count, 3)
        XCTAssertTrue(fixes.element(boundBy: 0).label.contains("date"))
        fixes.element(boundBy: 1).tap()
        XCTAssertTrue(app.textFields["focusedTotal"].waitForExistence(timeout: 10))
        app.buttons["cancelFocusedCorrection"].tap()
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let merchant = paper.buttons["reviewPaperMerchant"]
        let date = paper.buttons["reviewPaperDate"]
        let subtotal = paper.buttons["reviewPaperSubtotal"]
        let total = paper.buttons["reviewPaperTotal"]
        let item = paper.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paperLine-'")).firstMatch
        XCTAssertTrue(merchant.isHittable)
        XCTAssertTrue(item.label.contains("FICTIONAL APPLES"))
        XCTAssertEqual(merchant.value as? String, "Needs review")
        XCTAssertEqual(date.value as? String, "Needs review")
        XCTAssertEqual(subtotal.value as? String, "Needs review")
        XCTAssertEqual(total.value as? String, "Needs review")
        XCTAssertNotEqual(item.value as? String, "Needs review")
        XCTAssertFalse(app.buttons["finishSave"].isEnabled)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Partial receipt · dark"; shot.lifetime = .keepAlways; add(shot)
        merchant.tap()
        let merchantField = app.textFields["focusedMerchant"]
        XCTAssertTrue(merchantField.waitForExistence(timeout: 10))
        reveal(merchantField, in: app)
        merchantField.tap(); merchantField.typeText("FICTIONAL CORNER")
        app.buttons["cancelFocusedCorrection"].tap()
        XCTAssertTrue(merchant.waitForExistence(timeout: 10))
        XCTAssertTrue(merchant.label.contains("Merchant missing"))

        reveal(total, in: app); total.tap()
        XCTAssertTrue(app.textFields["focusedTotal"].waitForExistence(timeout: 10))
        app.buttons["cancelFocusedCorrection"].tap()
        let edit = app.buttons["editReviewFields"]
        reveal(edit, in: app); edit.tap()
        XCTAssertTrue(app.collectionViews["reviewScreen"].waitForExistence(timeout: 10))
        app.buttons["returnToReviewPaper"].tap()
        XCTAssertTrue(paper.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["finishSave"].isEnabled)
    }

    func testLongPaperKeepsPositionDuringOriginalComparison() {
        let app = sendAuditFixture("--p902-long-read")
        let paper = app.scrollViews["paperReview"]
        XCTAssertTrue(paper.waitForExistence(timeout: 10))
        paper.swipeUp()
        let edgeShot = XCTAttachment(screenshot: app.screenshot())
        edgeShot.name = "Long paper review bottom edge"; edgeShot.lifetime = .keepAlways; add(edgeShot)
        let row = paper.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paperLine-'"))
            .allElementsBoundByIndex.first { $0.isHittable && $0.frame.midY > app.frame.midY }
        guard let row else { return XCTFail("Expected a visible purchase after scrolling") }
        let id = row.identifier
        let y = row.frame.midY
        let top = row.frame.minY
        app.buttons["original"].tap()
        app.buttons["sourceDone"].tap()
        let returned = paper.buttons[id]
        XCTAssertTrue(returned.isHittable)
        XCTAssertEqual(returned.frame.midY, y, accuracy: 3)
        returned.tap()
        for (identifier, label) in [("focusedUnit", "Unit"), ("focusedUnitPrice", "Unit price")] {
            let field = app.textFields[identifier]
            reveal(field, in: app)
            XCTAssertEqual(field.label, label)
            field.tap()
            let done = app.buttons["focusedKeyboardDone"]
            XCTAssertTrue(done.isHittable)
            done.tap()
            XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        }
        let quantity = app.textFields["focusedQuantity"]
        reveal(quantity, in: app)
        quantity.tap(); quantity.typeText("2")
        app.buttons["cancelFocusedCorrection"].tap()
        XCTAssertEqual(returned.frame.midY, y, accuracy: 3)
        XCTAssertFalse(returned.label.contains("Quantity 2"))
        returned.tap()
        reveal(quantity, in: app)
        quantity.tap(); quantity.typeText("3")
        app.buttons["applyFocusedCorrection"].tap()
        XCTAssertTrue(returned.label.contains("Quantity 3"))
        XCTAssertEqual(returned.frame.minY, top, accuracy: 3)
        XCTAssertEqual(paper.buttons.matching(NSPredicate(format: "label CONTAINS 'Quantity 3'")).count, 1)
        app.buttons["finishSave"].tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 10))
        let reader = app.scrollViews["detailScreen"]
        let total = reader.descendants(matching: .any)["receiptPaperTotal"]
        for _ in 0..<14 {
            if total.isHittable && total.frame.maxY < app.buttons["edit"].frame.minY { break }
            reader.swipeUp()
        }
        XCTAssertTrue(total.isHittable)
        XCTAssertLessThan(total.frame.maxY, app.buttons["edit"].frame.minY)
    }

    func testWrappedPurchaseKeepsFullAmountAndRowAction() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "split", "--long-column-fixture", "--t05-light"]
        app.launch()
        let reader = app.scrollViews["detailScreen"]
        let lines = reader.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paperLine-'"))
        let first = lines.matching(NSPredicate(format: "label CONTAINS 'ORGANIC APPLES'")).firstMatch
        let second = lines.matching(NSPredicate(format: "label CONTAINS 'FICTIONAL TEA'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        XCTAssertTrue(first.label.contains("1240.01"))
        XCTAssertGreaterThan(first.frame.height, second.frame.height)
        XCTAssertEqual(first.frame.maxX, second.frame.maxX, accuracy: 1)
        XCTAssertEqual(second.frame.minY - first.frame.maxY, 14, accuracy: 1)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Wrapped purchase and trailing price"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        first.tap()
        XCTAssertTrue(app.buttons["editSavedLine"].waitForExistence(timeout: 5))
    }

    func testSavedItemDiscountRendersDirectlyUnderItsPurchase() {
        assertReceiptHierarchy(appearance: "light", flags: ["--t05-light"])
    }

    func testSavedReceiptHierarchyUsesThePaperAppearance() {
        assertReceiptHierarchy(appearance: "dark", flags: [])
        assertReceiptHierarchy(appearance: "white-paper", flags: ["--t05-white-paper"])
    }

    private func assertReceiptHierarchy(appearance: String, flags: [String]) {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "split", "--discount-layout-fixture"] + flags
        app.launch()
        let reader = app.scrollViews["detailScreen"]
        func row(_ text: String) -> XCUIElement {
            reader.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paperLine-' AND label CONTAINS %@", text)).firstMatch
        }
        let purchase = row("FICTIONAL APPLES"), discount = row("-1.00"), next = row("FICTIONAL TEA")
        XCTAssertTrue(purchase.waitForExistence(timeout: 30))
        XCTAssertGreaterThan(discount.frame.minY, purchase.frame.minY)
        XCTAssertLessThan(discount.frame.minY, next.frame.minY)
        XCTAssertEqual(discount.frame.minY - purchase.frame.maxY, 5, accuracy: 1)
        let betweenItems = next.frame.minY - discount.frame.maxY
        XCTAssertEqual(betweenItems, 14, accuracy: 1)
        XCTAssertTrue(purchase.label.contains("Quantity 2"))
        XCTAssertTrue(purchase.label.contains("5.00/each"))
        XCTAssertTrue(purchase.label.contains("Taxed"))
        XCTAssertFalse(app.staticTexts["Discounts to review"].exists)
        let subtotal = reader.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Subtotal'")).firstMatch
        let loyalty = row("-0.50"), unassigned = row("-0.20"), tax = row("0.63")
        XCTAssertTrue(unassigned.label.contains("Unassigned discount"))
        XCTAssertGreaterThan(loyalty.frame.minY, subtotal.frame.minY)
        XCTAssertGreaterThan(unassigned.frame.minY, loyalty.frame.minY)
        XCTAssertGreaterThan(tax.frame.minY, unassigned.frame.minY)
        let summarySpacing = unassigned.frame.midY - loyalty.frame.midY
        XCTAssertEqual(tax.frame.midY - unassigned.frame.midY, summarySpacing, accuracy: 1)
        XCTAssertEqual(loyalty.frame.midY - subtotal.frame.midY, summarySpacing, accuracy: 1)
        XCTAssertEqual(loyalty.frame.minY - subtotal.frame.maxY, betweenItems, accuracy: 1)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Receipt hierarchy " + appearance
        screenshot.lifetime = .keepAlways
        add(screenshot)
        discount.tap()
        XCTAssertTrue(app.buttons["editSavedLine"].waitForExistence(timeout: 5))
        app.terminate()
    }

    func testSavedDetailLineCancelAndSaveDraft() {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launchArguments = ["--t05-synthetic-preview", "split", "--t05-light"]
        app.launch()
        let reader = app.scrollViews["detailScreen"]
        let row = reader.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paperLine-'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        let id = row.identifier
        let original = row.label
        row.tap()
        app.buttons["editSavedLine"].tap()
        let quantity = app.textFields["focusedQuantity"]
        reveal(quantity, in: app)
        quantity.tap(); quantity.typeText("7")
        let next = app.buttons["focusedKeyboardNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 4))
        next.tap()
        XCTAssertTrue(app.textFields["focusedUnit"].isHittable)
        app.buttons["focusedKeyboardDone"].tap()
        app.buttons["cancelFocusedCorrection"].tap()
        XCTAssertEqual(reader.buttons[id].label, original)
        reader.buttons[id].tap()
        app.buttons["editSavedLine"].tap()
        reveal(quantity, in: app)
        quantity.tap(); quantity.typeText("7")
        let save = app.buttons["applyFocusedCorrection"]
        XCTAssertEqual(save.label, "Save draft")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        XCTAssertNotEqual(reader.buttons[id].label, original)
        XCTAssertTrue(app.staticTexts["Needs review"].exists)
        let tax = reader.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paperLine-' AND label BEGINSWITH 'Tax'")).firstMatch
        reveal(tax, in: app); tax.tap()
        app.buttons["editSavedLine"].tap()
        let name = app.textFields["focusedLineName"]
        reveal(name, in: app)
        XCTAssertEqual(name.value as? String, "FICTIONAL TAX")
        XCTAssertFalse(app.textFields["focusedQuantity"].exists)
        app.buttons["applyFocusedCorrection"].tap()
        app.buttons["edit"].tap()
        XCTAssertTrue(app.buttons["finishSave"].isEnabled)
    }

    func testRequiredAmountOpensFocusedCorrectionAndResumesAsDraft() {
        let app = sendAuditFixture("--p902-long-read", flags: ["--t05-light", "--p1702-missing-last-amount"])
        let paper = app.scrollViews["paperReview"]
        let blocker = app.buttons["reviewBlocker"]
        let finish = app.buttons["finishSave"]
        let cancel = app.buttons["cancelFocusedCorrection"]
        let amount = app.textFields["focusedLineAmount"]
        XCTAssertTrue(paper.waitForExistence(timeout: 12))
        XCTAssertTrue(blocker.label.contains("FICTIONAL ITEM 36"))
        XCTAssertFalse(finish.isEnabled)

        let blockerPosition = blocker.frame.minY
        blocker.tap()
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["focusedSourceRaster"].firstMatch.waitForExistence(timeout: 10))
        reveal(amount, in: app)
        amount.tap()
        amount.typeText("9.99")
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 8))
        XCTAssertEqual(blocker.frame.minY, blockerPosition, accuracy: 5)
        XCTAssertFalse(finish.isEnabled)

        XCUIDevice.shared.press(.home)
        app.activate()
        let resume = app.buttons["resumePendingImport"]
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        resume.tap()
        XCTAssertTrue(paper.waitForExistence(timeout: 12))
        XCTAssertFalse(finish.isEnabled)
        app.buttons["saveDraft"].tap()
        let edit = app.buttons["edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 15))
        XCTAssertEqual(edit.label, "Continue review")

        edit.tap()
        XCTAssertTrue(blocker.waitForExistence(timeout: 12))
        XCTAssertTrue(blocker.label.contains("FICTIONAL ITEM 36"))
        blocker.tap()
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        reveal(amount, in: app)
        let existingAmount = amount.value as? String ?? ""
        XCTAssertTrue(existingAmount.isEmpty || existingAmount == "Missing")
        amount.tap()
        amount.typeText("1.00")
        app.buttons["applyFocusedCorrection"].tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 8))
        XCTAssertFalse(blocker.exists)
        XCTAssertTrue(finish.isEnabled)
        finish.tap()
        XCTAssertTrue(app.images["receiptReviewedMark"].waitForExistence(timeout: 15))
        app.buttons["back"].tap()
        // The fictional wallet starts with three receipts. Finishing updates the saved draft.
        XCTAssertTrue(app.staticTexts["4 saved"].waitForExistence(timeout: 12))
    }

    func testPaperAmountMismatchCanBeSavedAsDraft() {
        let app = sendAuditFixture("--p901-clean-read")
        let paper = app.scrollViews["paperReview"]
        let row = paper.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paperLine-'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let amount = app.textFields["focusedLineAmount"]
        reveal(amount, in: app)
        amount.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "2.00")
        XCTAssertEqual(amount.value as? String, "2.00")
        app.buttons["applyFocusedCorrection"].tap()
        let blocker = app.buttons["reviewBlocker"]
        XCTAssertTrue(blocker.waitForExistence(timeout: 5))
        XCTAssertTrue(paper.exists)
        XCTAssertFalse(app.buttons["finishSave"].isEnabled)
        app.buttons["saveDraft"].tap()
        let edit = app.buttons["edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        XCTAssertEqual(edit.label, "Continue review")
        app.buttons["splitOpen"].tap()
        let reviewSplit = app.buttons["splitContinueReview"]
        XCTAssertTrue(reviewSplit.waitForExistence(timeout: 5))
        reviewSplit.tap()
        XCTAssertTrue(blocker.waitForExistence(timeout: 5))
        XCTAssertTrue(blocker.label.contains("do not match the printed total"))
        blocker.tap()
        let total = app.descendants(matching: .any)["totalField"].firstMatch
        XCTAssertTrue(total.isHittable)
        XCTAssertFalse(app.buttons["cancelFocusedCorrection"].exists)
        XCTAssertFalse(app.buttons["finishSave"].isEnabled)
        app.buttons["back"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        app.buttons["back"].tap()
        let search = app.buttons["receiptSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 10)); search.tap()
        let query = app.searchFields.firstMatch
        XCTAssertTrue(query.waitForExistence(timeout: 10))
        query.typeText("FICTIONAL PREVIEW\n")
        let result = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'search' AND label CONTAINS 'FICTIONAL PREVIEW' AND label CONTAINS 'Needs review'"
        )).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["searchResultCount"].label, "1 receipt")
        result.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        XCTAssertEqual(edit.label, "Continue review")
    }

    private func saveLongDraft() -> XCUIApplication {
        let app = sendAuditFixture("--p902-long-read", flags: ["--t05-light", "--p1702-missing-last-amount"])
        let save = app.buttons["saveDraft"]
        XCTAssertTrue(save.waitForExistence(timeout: 15))
        save.tap()
        let edit = app.buttons["edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 12))
        XCTAssertEqual(edit.label, "Continue review")
        return app
    }

    func testSavedDraftShortcutReopensAfterRelaunchAndClearsAfterFinish() {
        let app = saveLongDraft()
        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light"]
        app.launch()

        let shortcut = app.buttons["savedDraftShortcut"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 15))
        XCTAssertEqual(shortcut.value as? String, "1 saved draft")
        let paper = app.buttons.matching(NSPredicate(
            format: "identifier MATCHES 'receipt-[0-9]+' AND label CONTAINS 'FICTIONAL PREVIEW'")).firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 10))
        let originalY = paper.frame.minY
        let blocker = app.buttons["reviewBlocker"]
        let amount = app.textFields["focusedLineAmount"]
        let cancelCorrection = app.buttons["cancelFocusedCorrection"]
        let finish = app.buttons["finishSave"]

        shortcut.tap()
        XCTAssertTrue(blocker.waitForExistence(timeout: 12))
        XCTAssertTrue(blocker.label.contains("FICTIONAL ITEM 36"))
        XCTAssertFalse(app.buttons["edit"].exists)
        blocker.tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 10))
        XCTAssertTrue(["", "Missing"].contains(amount.value as? String ?? ""))
        XCTAssertTrue(app.descendants(matching: .any)["focusedSourceRaster"].firstMatch.waitForExistence(timeout: 10))
        reveal(amount, in: app)
        amount.tap()
        amount.typeText("9.99")
        app.buttons["applyFocusedCorrection"].tap()
        XCTAssertTrue(cancelCorrection.waitForNonExistence(timeout: 10))
        app.buttons["back"].tap()
        app.buttons["Discard changes"].firstMatch.tap()
        XCTAssertTrue(shortcut.waitForExistence(timeout: 12))
        XCTAssertEqual(paper.frame.minY, originalY, accuracy: 5)

        shortcut.tap()
        XCTAssertTrue(blocker.waitForExistence(timeout: 10))
        blocker.tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 10))
        XCTAssertTrue(["", "Missing"].contains(amount.value as? String ?? ""))
        reveal(amount, in: app)
        amount.tap()
        amount.typeText("1.00")
        app.buttons["applyFocusedCorrection"].tap()
        XCTAssertTrue(cancelCorrection.waitForNonExistence(timeout: 10))
        XCTAssertTrue(finish.isEnabled)
        finish.tap()
        XCTAssertTrue(app.navigationBars["Receipt saved"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["receiptReviewedMark"].waitForExistence(timeout: 15))
        let edit = app.buttons["edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        XCTAssertEqual(edit.label, "Edit receipt")
        edit.tap()
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        app.buttons["back"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "A subsequent edit still returns to receipt detail")
        app.buttons["back"].tap()
        XCTAssertTrue(app.staticTexts["4 saved"].waitForExistence(timeout: 12))
        XCTAssertFalse(shortcut.exists)
    }

    func testSavedDraftChooserKeepsPendingImportAndOmitsArchive() {
        let app = saveLongDraft()
        let back = app.buttons["back"]
        back.tap()
        let second = app.buttons.matching(NSPredicate(
            format: "identifier MATCHES 'receipt-[0-9]+' AND label CONTAINS 'SYNTHETIC MARKET'")).firstMatch
        for _ in 0..<3 {
            if second.exists && second.isHittable && second.frame.minY > 125 { break }
            app.swipeDown()
        }
        XCTAssertTrue(second.isHittable)
        second.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.09)).tap()
        let edit = app.buttons["edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        let save = app.buttons["saveDraft"]
        XCTAssertTrue(save.waitForExistence(timeout: 12)); save.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 12))
        back.tap()

        let importButton = app.buttons["import"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 12)); importButton.tap()
        app.buttons["Photo library"].tap()
        if app.staticTexts["Private Access to Photos"].firstMatch.waitForExistence(timeout: 2) {
            app.buttons["Close"].firstMatch.tap()
        }
        let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,' AND label CONTAINS '2036'")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 15), "Install the fictional Photos fixture from the import demo first")
        photo.tap()
        let addSelection = app.buttons["Add"].firstMatch
        XCTAssertTrue(addSelection.waitForExistence(timeout: 5))
        addSelection.tap()
        let readingMethod = app.buttons["readLocal"]
        XCTAssertTrue(readingMethod.waitForExistence(timeout: 12))
        XCUIDevice.shared.press(.home)
        app.activate()

        let resumeImport = app.buttons["resumePendingImport"]
        XCTAssertFalse(resumeImport.exists)
        let shortcut = app.buttons["reviewInbox"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 15))
        XCTAssertEqual(shortcut.value as? String, "3 receipts")
        let wallet = XCTAttachment(screenshot: app.screenshot())
        wallet.name = "Saved drafts and unfinished import in Wallet"; wallet.lifetime = .keepAlways; add(wallet)
        let chooser = app.navigationBars["To review"]
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'savedDraft-'"))
        let previousPaper = app.buttons.matching(NSPredicate(
            format: "identifier MATCHES 'receipt-[0-9]+' AND label CONTAINS 'FICTIONAL PREVIEW'")).firstMatch
        XCTAssertTrue(previousPaper.isHittable)
        let previousY = previousPaper.frame.minY
        shortcut.tap()
        XCTAssertTrue(chooser.waitForExistence(timeout: 10))
        XCTAssertEqual(choices.count, 2)
        XCTAssertTrue(choices.element(boundBy: 0).label.contains("FICTIONAL PREVIEW"))
        XCTAssertTrue(choices.element(boundBy: 1).label.contains("SYNTHETIC MARKET"))
        chooser.buttons["Done"].tap()
        XCTAssertTrue(chooser.waitForNonExistence(timeout: 10))
        XCTAssertEqual(previousPaper.frame.minY, previousY, accuracy: 5)

        let market = app.buttons.matching(NSPredicate(
            format: "identifier MATCHES 'receipt-[0-9]+' AND label CONTAINS 'SYNTHETIC MARKET'")).firstMatch
        shortcut.tap()
        XCTAssertTrue(chooser.waitForExistence(timeout: 10))
        choices.matching(NSPredicate(format: "label CONTAINS 'FICTIONAL PREVIEW'")).firstMatch.tap()
        let blocker = app.buttons["reviewBlocker"]
        XCTAssertTrue(blocker.waitForExistence(timeout: 12))
        XCTAssertTrue(blocker.label.contains("FICTIONAL ITEM 36"))
        back.tap()
        XCTAssertTrue(shortcut.waitForExistence(timeout: 12))
        XCTAssertEqual(previousPaper.frame.minY, previousY, accuracy: 5)
        XCTAssertFalse(resumeImport.exists)

        reveal(market, in: app)
        market.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.09)).tap()
        let merchant = app.staticTexts["receiptPaperMerchant"]
        XCTAssertTrue(merchant.waitForExistence(timeout: 10))
        XCTAssertEqual(merchant.label, "SYNTHETIC MARKET")
        XCTAssertTrue(app.buttons["receiptOptions"].waitForExistence(timeout: 10))
        app.buttons["receiptOptions"].tap(); app.buttons["Archive receipt"].tap()
        let oneDraft = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "2 receipts"), object: shortcut)
        XCTAssertEqual(XCTWaiter.wait(for: [oneDraft], timeout: 12), .completed)
        XCTAssertTrue(market.waitForNonExistence(timeout: 10))
        if app.buttons["searchFilters"].exists {
            app.buttons["searchFilters"].tap()
        } else {
            app.buttons["OverflowBarButtonItem"].tap()
            app.buttons["Filters"].tap()
        }
        app.buttons["filterCollection"].tap(); app.buttons["Archive"].tap()
        app.buttons["applySearchFilters"].tap()
        XCTAssertTrue(market.waitForExistence(timeout: 10))
        XCTAssertFalse(shortcut.exists)
        resumeImport.tap()
        XCTAssertTrue(readingMethod.waitForExistence(timeout: 12))
    }

    func testSavedDraftShortcutRemainsReachableAtMaximumTextSize() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "correction-long", "--t05-large-text", "--t05-reduce-motion"]
        app.launch()
        let review = app.buttons["reviewBlocker"]
        XCTAssertTrue(review.waitForExistence(timeout: 20))
        app.buttons["back"].tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 12))
        app.buttons["back"].tap()
        let shortcut = app.buttons["savedDraftShortcut"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 12))
        XCTAssertTrue(shortcut.isHittable)
        XCTAssertGreaterThanOrEqual(shortcut.frame.height, 44)
        XCTAssertLessThanOrEqual(shortcut.frame.maxX, app.frame.maxX)
        XCTAssertFalse(shortcut.frame.intersects(app.buttons["import"].frame))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Saved draft shortcut at maximum text size"; shot.lifetime = .keepAlways; add(shot)
        shortcut.tap()
        XCTAssertTrue(review.waitForExistence(timeout: 12))
    }

    func testOfflineRecoveryPreviewsAgainBeforeSending() {
        let app = sendAuditFixture("--p904-offline")
        XCTAssertTrue(app.buttons["recoverLocal"].waitForExistence(timeout: 10))
        app.buttons["recoverAISettings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["aiCurrentModel"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["enableAIRecognition"].exists)
        app.buttons["Done"].tap()
        app.buttons["recoverPreview"].tap()
        let review = app.buttons["reviewUpload"]
        XCTAssertTrue(review.waitForExistence(timeout: 10))
        review.tap()
        let send = app.buttons["sendReceiptAI"]
        reveal(send, in: app)
        XCTAssertFalse(send.isEnabled)
    }

    func testFailedReadKeepsOriginalForManualEntry() {
        let app = sendAuditFixture("--p901-failed-read")
        let manual = app.buttons["manual"]
        XCTAssertTrue(manual.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["AI reading timed out"].exists)
        let local = app.buttons["recoverLocal"]
        let retry = app.buttons["recoverPreview"]
        XCTAssertTrue(local.isHittable)
        XCTAssertTrue(retry.isHittable)
        XCTAssertGreaterThan(retry.frame.midY, local.frame.midY)
        let failure = XCTAttachment(screenshot: app.screenshot())
        failure.name = "Read recovery"; failure.lifetime = .keepAlways; add(failure)
        app.buttons["original"].tap()
        app.buttons["sourceDone"].tap()
        let aiSettings = app.buttons["recoverAISettings"]
        XCTAssertTrue(aiSettings.isHittable)
        aiSettings.tap()
        XCTAssertTrue(app.descendants(matching: .any)["aiCurrentModel"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        manual.tap()
        XCTAssertTrue(app.buttons["saveDraft"].waitForExistence(timeout: 10))
    }
}

extension ReceiptUploadUITests {
    func testPhotoAdjustmentBackNavigationAndLocalReading() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture", "--t05-light"]
        app.launch()
        XCTAssertTrue(app.buttons["uploadFixture"].waitForExistence(timeout: 20)); app.buttons["uploadFixture"].tap()
        let rotate = app.buttons["rotateImportPhoto"]
        XCTAssertTrue(rotate.waitForExistence(timeout: 10)); rotate.tap()
        let ai = app.buttons["previewAI"]
        XCTAssertTrue(ai.waitForExistence(timeout: 5)); ai.tap()
        XCTAssertTrue(app.buttons["reviewUpload"].waitForExistence(timeout: 5))
        app.buttons["back"].tap()
        XCTAssertTrue(rotate.waitForExistence(timeout: 5))
        app.buttons["resetImportPhoto"].tap()
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Reading choices on Check photo"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["readLocal"].tap()
        XCTAssertTrue(app.buttons["saveDraft"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["sendReceiptAI"].exists)
    }
}


extension ReceiptUploadUITests {
    func testExplicitCropWithInsetCornersAndApply() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture", "--t05-light"]
        app.launch()
        XCTAssertTrue(app.buttons["uploadFixture"].waitForExistence(timeout: 20)); app.buttons["uploadFixture"].tap()
        XCTAssertTrue(app.buttons["cropImportPhoto"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Check photo"].exists)
        XCTAssertTrue(app.staticTexts["Check that the receipt is sharp, upright and complete. Your original stays unchanged."].isHittable)
        app.buttons["cropImportPhoto"].tap()
        app.buttons["back"].tap()
        XCTAssertTrue(app.staticTexts["Check photo"].waitForExistence(timeout: 5))
        app.buttons["cropImportPhoto"].tap()
        let corner = app.descendants(matching: .any)["importHandle-0-4"]
        XCTAssertTrue(corner.waitForExistence(timeout: 5))
        XCTAssertTrue(corner.isHittable)
        XCTAssertGreaterThan(corner.frame.minX, 20)
        XCTAssertLessThan(corner.frame.maxX, app.frame.width - 20)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Inset white crop corners"; shot.lifetime = .keepAlways; add(shot)
        let start = corner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -45, dy: -30)))
        XCTAssertFalse(app.buttons["readLocal"].exists)
        XCTAssertFalse(app.buttons["previewAI"].exists)
        app.buttons["applyImportCrop"].tap()
        XCTAssertTrue(app.staticTexts["Check photo"].waitForExistence(timeout: 5))
        XCTAssertFalse(corner.exists)
        XCTAssertTrue(app.buttons["readLocal"].waitForExistence(timeout: 5))
    }
    func testReadingStatusVisibleAndCanStop() {
        let app = sendAuditFixture("--import-loading-fixture")
        XCTAssertTrue(app.buttons["cancelImport"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Reading your receipt"].exists)
        XCTAssertTrue(app.staticTexts["Using Gemini"].exists)
        XCTAssertTrue(app.buttons["cancelImport"].isHittable)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Reading status"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["cancelImport"].tap()
        XCTAssertTrue(app.buttons["recoverLocal"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Continue with your photo"].exists)
        XCTAssertTrue(app.buttons["recoverPreview"].exists)
    }

    func testLongWaitWithReduceMotionKeepsStopReachable() {
        let app = sendAuditFixture("--import-loading-fixture", flags: ["--t05-reduce-motion", "--p1201-large-reading"])
        let status = app.staticTexts["Taking longer than usual"]
        XCTAssertTrue(status.waitForExistence(timeout: 12))
        let stop = app.buttons["cancelImport"]
        XCTAssertTrue(stop.isHittable)
        XCTAssertLessThan(status.frame.maxY, stop.frame.minY)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Reading status with Reduce Motion and large text"
        shot.lifetime = .keepAlways
        add(shot)
        stop.tap()
        XCTAssertTrue(app.buttons["recoverLocal"].waitForExistence(timeout: 10))
    }

}

extension ReceiptUploadUITests {
    func testStepsFitAndToolsKeepTheirAlignment() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--p805-upload-fixture", "--t05-light"]
        app.launch()
        XCTAssertTrue(app.buttons["uploadFixture"].waitForExistence(timeout: 20)); app.buttons["uploadFixture"].tap()
        let photoNext = app.buttons["readLocal"]
        XCTAssertTrue(photoNext.waitForExistence(timeout: 10))
        let progress = app.descendants(matching: .any)["receiptImportProgress"].firstMatch
        XCTAssertTrue(progress.exists)
        XCTAssertEqual(progress.value as? String, "Photo, step 1 of 3")
        let progressFrame = progress.frame
        let photoTip = app.staticTexts["Check that the receipt is sharp, upright and complete. Your original stays unchanged."]
        XCTAssertTrue(photoTip.isHittable)
        XCTAssertLessThan(photoTip.frame.maxY, photoNext.frame.minY)
        let ai = app.buttons["previewAI"]
        XCTAssertTrue(ai.isHittable)
        XCTAssertEqual(ai.label, "Read with AI")
        XCTAssertEqual(photoNext.label, "Read on device")
        XCTAssertLessThanOrEqual(ai.frame.maxY, photoNext.frame.minY)
        XCTAssertEqual(ai.frame.minX, photoNext.frame.minX, accuracy: 1)
        XCTAssertEqual(ai.frame.maxX, photoNext.frame.maxX, accuracy: 1)
        XCTAssertEqual(ai.frame.minX, app.buttons["cropImportPhoto"].frame.minX - 4, accuracy: 1)
        XCTAssertEqual(ai.frame.maxX, app.buttons["resetImportPhoto"].frame.maxX + 4, accuracy: 1)
        XCTAssertFalse(app.staticTexts["Choose reading method"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Import photo check"; shot.lifetime = .keepAlways; add(shot)
        ai.tap()
        let draw = app.buttons["drawCovers"], undo = app.buttons["Undo"], delete = app.buttons["Delete selected cover"]
        XCTAssertTrue(draw.waitForExistence(timeout: 5))
        XCTAssertEqual(progress.value as? String, "Read, step 2 of 3")
        XCTAssertEqual(progress.frame.minY, progressFrame.minY, accuracy: 2)
        let initial = draw.frame
        for tool in [undo, delete] {
            XCTAssertEqual(tool.frame.width, initial.width, accuracy: 1)
            XCTAssertEqual(tool.frame.height, initial.height, accuracy: 1)
            XCTAssertEqual(tool.frame.midY, initial.midY, accuracy: 1)
        }
        draw.tap()
        XCTAssertEqual(draw.frame.width, initial.width, accuracy: 1)
        XCTAssertEqual(draw.frame.midY, initial.midY, accuracy: 1)
        let tip = app.staticTexts["Drag over sensitive details. Use two fingers to move the photo. Keep items and prices visible."]
        XCTAssertTrue(tip.isHittable)
        XCTAssertLessThan(tip.frame.maxY, app.buttons["reviewUpload"].frame.minY)
        let tools = XCTAttachment(screenshot: app.screenshot()); tools.name = "Aligned drawing tools"; tools.lifetime = .keepAlways; add(tools)
        app.buttons["reviewUpload"].tap()
        let consent = app.switches["uploadConsent"]
        XCTAssertTrue(consent.waitForExistence(timeout: 5)); XCTAssertTrue(consent.isHittable)
        XCTAssertTrue(app.descendants(matching: .any)["Google data-use terms"].firstMatch.isHittable)
        XCTAssertEqual(progress.value as? String, "Read, step 2 of 3")
        XCTAssertEqual(progress.frame.minY, progressFrame.minY, accuracy: 2)
        let edit = app.buttons["Edit hidden areas"]
        XCTAssertTrue(edit.isHittable)
        XCTAssertLessThan(edit.frame.maxY, app.buttons["sendReceiptAI"].frame.minY)
        let confirmation = XCTAttachment(screenshot: app.screenshot()); confirmation.name = "Single page upload confirmation"; confirmation.lifetime = .keepAlways; add(confirmation)
    }
}

extension ReceiptUploadUITests {
    func testWalletKeepsCurrentImportWaitingPhotosAndSavedDraftsDistinct() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty", "--t05-light"]
        app.launch()

        func selectPhotos(_ offsets: [Int]) {
            if app.staticTexts["Private Access to Photos"].firstMatch.waitForExistence(timeout: 3) {
                app.buttons["Close"].firstMatch.tap()
            }
            let fixtures = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,' AND label CONTAINS '2036'"))
            XCTAssertTrue(fixtures.firstMatch.waitForExistence(timeout: 12))
            let labels = fixtures.allElementsBoundByIndex.map(\.label).sorted()
            XCTAssertEqual(labels.count, 3, "Install the three dated fictional photos into the isolated simulator")
            for offset in offsets {
                app.images.matching(NSPredicate(format: "label == %@", labels[offset])).firstMatch.tap()
            }
            app.buttons["Add"].firstMatch.tap()
        }

        let inbox = app.navigationBars["To review"]
        let importButton = app.buttons["import"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 15)); importButton.tap()
        app.buttons["Photo library"].tap()
        selectPhotos([0, 1])
        XCTAssertTrue(inbox.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["2 receipts waiting"].exists)
        inbox.buttons["Done"].tap()

        let inboxButton = app.buttons["reviewInbox"]
        XCTAssertTrue(inboxButton.waitForExistence(timeout: 8))
        XCTAssertEqual(inboxButton.value as? String, "2 receipts")
        inboxButton.tap()
        app.buttons["sharedInboxReceipt-1"].tap()
        let readLocal = app.buttons["readLocal"]
        let saveDraft = app.buttons["saveDraft"]
        XCTAssertTrue(readLocal.waitForExistence(timeout: 12)); readLocal.tap()
        XCTAssertTrue(saveDraft.waitForExistence(timeout: 20)); saveDraft.tap()
        let reviewAfterSave = app.buttons["reviewNextAfterSave"]
        XCTAssertTrue(reviewAfterSave.waitForExistence(timeout: 12))
        XCTAssertEqual(reviewAfterSave.label, "Review next receipt")
        reviewAfterSave.tap()
        XCTAssertTrue(readLocal.waitForExistence(timeout: 12))

        app.buttons["back"].tap()
        app.buttons["pauseReceiptImport"].firstMatch.tap()
        XCTAssertTrue(inboxButton.waitForExistence(timeout: 12))
        let options = app.buttons["pendingImportOptions"]
        options.tap(); app.buttons["pickPhotosForReview"].tap()
        selectPhotos([2])
        XCTAssertTrue(inbox.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["In progress"].exists)
        XCTAssertTrue(app.buttons["resumeImportFromSharedInbox"].isHittable)
        let waiting = app.buttons["sharedInboxReceipt-1"]
        XCTAssertTrue(waiting.isHittable); waiting.tap()
        XCTAssertTrue(app.navigationBars["Receipt 1"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["waitingReceiptPreviewZoomIn"].waitForExistence(timeout: 10))
        app.navigationBars["Receipt 1"].buttons.firstMatch.tap()
        inbox.buttons["Done"].tap()

        XCTAssertTrue(inboxButton.waitForExistence(timeout: 10))
        XCTAssertEqual(inboxButton.value as? String, "3 receipts")
        XCTAssertFalse(app.buttons["savedDraftShortcut"].exists)
        XCTAssertFalse(app.buttons["resumePendingImport"].exists)
        let wallet = XCTAttachment(screenshot: app.screenshot())
        wallet.name = "Wallet with an import, a waiting photo and a saved draft"
        wallet.lifetime = .keepAlways
        add(wallet)

        inboxButton.tap()
        XCTAssertTrue(inbox.waitForExistence(timeout: 10))
        app.buttons["resumeImportFromSharedInbox"].tap()
        XCTAssertTrue(readLocal.waitForExistence(timeout: 12)); readLocal.tap()
        XCTAssertTrue(saveDraft.waitForExistence(timeout: 20)); saveDraft.tap()
        XCTAssertTrue(reviewAfterSave.waitForExistence(timeout: 12))
        app.buttons["back"].tap()
        XCTAssertTrue(inboxButton.waitForExistence(timeout: 10))
        XCTAssertEqual(inboxButton.value as? String, "3 receipts")
        inboxButton.tap()
        XCTAssertTrue(inbox.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["sharedInboxReceipt-1"].exists)
        XCTAssertFalse(app.buttons["resumeImportFromSharedInbox"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'savedDraft-'" )).count, 2)
    }
}
