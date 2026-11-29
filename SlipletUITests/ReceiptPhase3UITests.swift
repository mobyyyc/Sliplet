import XCTest

@MainActor final class ReceiptPhase3UITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    private func launch(_ mode: String = "one", light: Bool = true, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", mode] + (light ? ["--t05-light"] : []) + extra
        app.launch(); return app
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot()); image.name = "p3-fictional-" + name
        image.lifetime = .keepAlways; add(image)
    }
    private func reveal(_ element: XCUIElement, app: XCUIApplication) {
        for _ in 0..<18 {
            if element.exists && element.isHittable && element.frame.midY > 135 && element.frame.midY < app.frame.maxY - 150 { return }
            let form = app.collectionViews["reviewScreen"]
            if element.exists && element.frame.midY < 135 { form.swipeDown() } else { form.swipeUp() }
        }
        XCTAssertTrue(element.isHittable)
    }
    func testShortNativeSwipesRevealWithoutExecuting() {
        let app = launch()
        let card = app.buttons["receipt-0"]
        XCTAssertTrue(card.waitForExistence(timeout: 30))
        let center = card.frame.midX
        let action = app.buttons["swipeAction-receipt-0"]
        for (startX, endX, label) in [(0.80, 0.43, "Delete"), (0.20, 0.57, "Archive")] {
            let start = card.coordinate(withNormalizedOffset: CGVector(dx: startX, dy: 0.14))
            let end = card.coordinate(withNormalizedOffset: CGVector(dx: endX, dy: 0.14))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            XCTAssertTrue(action.waitForExistence(timeout: 5))
            XCTAssertTrue(action.label.hasPrefix(label))
            XCTAssertFalse(app.alerts.firstMatch.exists)
            XCTAssertTrue(app.staticTexts["1 saved"].exists)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
            XCTAssertTrue(action.waitForNonExistence(timeout: 5))
            XCTAssertEqual(card.frame.midX, center, accuracy: 2)
        }
        app.terminate()
    }
    func testOpeningUnchangedEditPreservesReviewAndCancelsWithoutDiscard() {
        let app = launch("review", extra: ["--t05-reduce-motion"])
        XCTAssertTrue(app.buttons["finishSave"].waitForExistence(timeout: 30))
        // XCTest retains noninteractive metadata for mounted, accessibility-hidden SwiftUI text.
        // Check interaction; physical VoiceOver navigation is a separate acceptance step.
        XCTAssertFalse(app.staticTexts["receiptPaperMerchant"].isHittable, "The retained reader must not receive interaction beneath the edit form")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'receipt-'")).count, 0)
        capture(app, "existing-reviewed-edit")
        XCTAssertTrue(app.buttons["finishSave"].isEnabled)
        app.buttons["back"].tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Discard changes"].exists)
        app.terminate()
    }
    func testRealEditCanFinishAndStillConfirmsDiscard() {
        let app = launch("review", extra: ["--t05-reduce-motion"])
        XCTAssertTrue(app.buttons["finishSave"].waitForExistence(timeout: 30))
        let date = app.buttons["dateField"]; reveal(date, app: app); date.tap()
        XCTAssertTrue(app.buttons["confirmReceiptDate"].waitForExistence(timeout: 5)); app.buttons["confirmReceiptDate"].tap()
        XCTAssertTrue(app.buttons["confirmReceiptDate"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["finishSave"].isEnabled)
        let merchant = app.textFields["merchantField"]; reveal(merchant, app: app)
        merchant.tap(); merchant.typeText(" UPDATED")
        if app.buttons["keyboardDone"].exists { app.buttons["keyboardDone"].tap() }
        XCTAssertTrue(app.buttons["finishSave"].isEnabled)
        capture(app, "edited-can-finish")
        app.buttons["back"].tap(); XCTAssertTrue(app.buttons["Discard changes"].waitForExistence(timeout: 5))
        app.buttons["Discard changes"].tap(); XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 5))
        app.terminate()
    }
    func testVerticalScrollDismissesNativeReceiptSwipe() {
        let app = launch("many")
        let card = app.buttons["receipt-0"]
        XCTAssertTrue(card.waitForExistence(timeout: 30))
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.14))
            .press(forDuration: 0.05, thenDragTo: card.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.14)),
                   withVelocity: .slow, thenHoldForDuration: 0.1)
        let action = app.buttons["swipeAction-receipt-0"]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        app.swipeUp()
        XCTAssertTrue(action.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.terminate()
    }
    func testLargeDarkReviewActionsFitAndStorageCopyMatchesBackups() {
        let app = launch("review", light: false, extra: ["--t05-large-text", "--t05-reduce-motion", "--t05-opaque", "--t05-contrast"])
        let save = app.buttons["saveDraft"], finish = app.buttons["finishSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 30)); XCTAssertTrue(save.isHittable); XCTAssertTrue(finish.isHittable)
        for action in [save, finish] {
            XCTAssertGreaterThanOrEqual(action.frame.minX, app.frame.minX)
            XCTAssertLessThanOrEqual(action.frame.maxX, app.frame.maxX)
            XCTAssertGreaterThanOrEqual(action.frame.height, 44)
        }
        let footer = app.staticTexts["reviewStorageFooter"]; reveal(footer, app: app)
        XCTAssertTrue(footer.label.contains("encrypted backup")); XCTAssertFalse(footer.label.contains("no export"))
        capture(app, "large-dark-adaptive-actions")
        app.terminate()
    }

    func testUnchangedFinishReturnsDirectlyToReviewedReceipt() {
        let app = launch("review", extra: ["--t05-reduce-motion"])
        XCTAssertTrue(app.buttons["finishSave"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["finishSave"].isEnabled); app.buttons["finishSave"].tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 10)); XCTAssertFalse(app.buttons["Discard changes"].exists)
        capture(app, "unchanged-finish-retains-receipt"); app.terminate()
    }

    func testEditingAndCancelRetainLongReaderScrollPosition() {
        let app = launch("long", extra: ["--t05-reduce-motion"])
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 30))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: app.buttons["edit"])
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        let total = app.descendants(matching: .any)["receiptPaperTotal"]
        for _ in 0..<10 {
            if total.exists && total.isHittable && total.frame.maxY < app.buttons["edit"].frame.minY - 12 { break }
            app.scrollViews["detailScreen"].swipeUp()
        }
        XCTAssertTrue(total.isHittable, "Total frame \(total.frame), reader \(app.scrollViews["detailScreen"].frame), Edit \(app.buttons["edit"].frame)"); let y = total.frame.minY
        capture(app, "reader-before-edit")
        app.buttons["edit"].tap(); XCTAssertTrue(app.buttons["finishSave"].waitForExistence(timeout: 5))
        app.buttons["back"].tap(); XCTAssertTrue(app.buttons["finishSave"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(total.isHittable); XCTAssertEqual(total.frame.minY, y, accuracy: 4)
        capture(app, "reader-after-edit-cancel"); app.terminate()
    }

    func testCompletedReceiptResumesInterruptedEditFromDetailAndCanDiscard() {
        let app = launch("long", extra: ["--long-share-fixture", "--t05-reduce-motion"])
        let edit = app.buttons["edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 30))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: edit)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        edit.tap()
        let merchant = app.textFields["merchantField"]
        XCTAssertTrue(merchant.waitForExistence(timeout: 10))
        let savedMerchant = merchant.value as? String ?? ""
        XCTAssertTrue(savedMerchant.hasPrefix("SYNTHETIC"))
        merchant.tap()
        merchant.typeText(" EDIT IN PROGRESS")
        let editedMerchant = merchant.value as? String
        XCTAssertTrue(editedMerchant?.contains("EDIT IN PROGRESS") == true)
        if app.buttons["keyboardDone"].exists { app.buttons["keyboardDone"].tap() }
        let item = app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND value == %@", "lineName-", "TEST GROCERY 6")).firstMatch
        reveal(item, app: app)
        let itemID = item.identifier
        item.tap()
        item.typeText(" REVISED")
        if app.buttons["keyboardDone"].exists { app.buttons["keyboardDone"].tap() }
        let editedItem = app.textFields[itemID].value as? String
        XCTAssertTrue(editedItem?.contains("REVISED") == true)
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light", "--t05-reduce-motion"]
        app.launch()

        let search = app.buttons["receiptSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        search.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        field.typeText(savedMerchant + "\n")
        let receipt = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "searchReceipt-", savedMerchant)).firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 10))
        receipt.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        XCTAssertEqual(edit.label, "Continue editing")
        XCTAssertTrue(app.images["receiptReviewedMark"].exists)
        edit.tap()
        let resumedItem = app.textFields[itemID]
        XCTAssertTrue(resumedItem.waitForExistence(timeout: 10))
        XCTAssertTrue(resumedItem.isHittable)
        XCTAssertEqual(resumedItem.value as? String, editedItem)
        for _ in 0..<8 {
            if merchant.isHittable { break }
            app.collectionViews["reviewScreen"].swipeDown()
        }
        XCTAssertEqual(merchant.value as? String, editedMerchant)
        app.buttons["back"].tap()
        app.buttons["Discard changes"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        XCTAssertEqual(edit.label, "Edit receipt")
        XCTAssertTrue(app.images["receiptReviewedMark"].exists)
    }

    func testNativeScreenStructuralAccessibilityWithoutWaivers() throws {
        for mode in ["wallet", "detail", "review", "source", "library"] {
            let app = launch(mode)
            let target = mode == "wallet" ? "receipt-0" : mode == "detail" ? "edit" : mode == "review" ? "saveDraft" : mode == "source" ? "sourceDone" : "walletTab"
            XCTAssertTrue(app.buttons[target].waitForExistence(timeout: 30))
            try app.performAccessibilityAudit(for: [.elementDetection, .hitRegion, .sufficientElementDescription]) { issue in
                print("P3_FICTIONAL_STRUCTURE " + mode + " " + issue.detailedDescription + " element=" + (issue.element?.debugDescription ?? "none"))
                return false
            }
            capture(app, "structural-" + mode)
            app.terminate()
        }
    }

}
