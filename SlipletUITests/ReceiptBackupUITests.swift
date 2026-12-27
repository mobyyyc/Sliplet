import XCTest

/// Only the disposable Simulator and existing fictional preview store are used.
@MainActor final class ReceiptBackupUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    private func launch(light: Bool = true, large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet", "--t05-reduce-motion", "--p205-backup-fixture"]
        if light { app.launchArguments.append("--t05-light") }
        if large { app.launchArguments.append("--t05-large-text") }
        app.launch()
        openBackupSettings(app)
        return app
    }
    private func openBackupSettings(_ app: XCUIApplication) {
        let settings = app.buttons["walletSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 30)); settings.tap()
        let backups = app.buttons["backupSettings"]
        XCTAssertTrue(backups.waitForExistence(timeout: 10))
        for _ in 0..<6 where !backups.isHittable { app.swipeUp() }
        XCTAssertTrue(backups.isHittable); backups.tap()
        XCTAssertTrue(app.navigationBars["Encrypted backups"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["exportBackup"].waitForExistence(timeout: 10))
    }
    private func closeSettings(_ app: XCUIApplication) {
        let backups = app.navigationBars["Encrypted backups"]
        XCTAssertTrue(backups.waitForExistence(timeout: 10))
        backups.buttons.firstMatch.tap()
        let settings = app.navigationBars["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.buttons["Done"].tap()
    }
    private func type(_ field: XCUIElement, _ value: String) { XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText(value) }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    func testVerifyArchiveWithoutRestore() {
        let app = launch()
        app.buttons["verifyBackup"].tap()
        XCTAssertTrue(app.navigationBars["Verify backup"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.secureTextFields["backupPasswordConfirmation"].exists)
        app.buttons["useFictionalBackup"].tap()
        let message = app.staticTexts["backupMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 20))
        XCTAssertTrue(message.label.contains("Backup verified"))
        XCTAssertFalse(app.buttons["confirmBackupRestore"].exists)
        app.buttons["closeBackup"].tap()
        closeSettings(app)
    }

    func testPasswordConfirmationExportPickerCancelAndUsableWallet() {
        let app = launch(); app.buttons["exportBackup"].tap()
        let choose = app.buttons["chooseBackupDestination"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5)); XCTAssertFalse(choose.isEnabled)
        type(app.secureTextFields["backupPassword"], "fictional-backup-password")
        XCTAssertFalse(choose.isEnabled)
        type(app.secureTextFields["backupPasswordConfirmation"], "fictional")
        XCTAssertTrue(app.staticTexts["backupPasswordFeedback"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["backupPasswordFeedback"].label, "Passwords don’t match.")
        XCTAssertFalse(choose.isEnabled)
        type(app.secureTextFields["backupPasswordConfirmation"], "-backup-password")
        XCTAssertFalse(app.staticTexts["backupPasswordFeedback"].exists)
        XCTAssertTrue(choose.isEnabled)
        capture(app, "fictional-backup-export-form")
        choose.tap()
        XCTAssertTrue(app.buttons["DOCPicker.actionButton"].waitForExistence(timeout: 30))
        capture(app, "fictional-encrypted-export-files-picker")
        // The system's Cancel host is not exposed as a tappable AX button on this runtime.
        // Exercise the native sheet-dismiss gesture, which revokes the same export session.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.085))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(app.staticTexts["backupMessage"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["backupMessage"].label.contains("cancelled"))
        let close = app.buttons["closeBackup"]; XCTAssertTrue(close.isEnabled); close.tap()
        closeSettings(app)
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10)); XCTAssertTrue(app.buttons["import"].isEnabled)
        app.terminate()
    }
    func testExplicitRestoreFilesPickerCancelAndDarkForm() {
        let app = launch(light: false)
        XCTAssertTrue(app.buttons["exportBackup"].label.contains("Files"))
        XCTAssertTrue(app.buttons["restoreBackup"].label.contains("without replacing"))
        capture(app, "Backup choices")
        app.buttons["restoreBackup"].tap()
        let choose = app.buttons["chooseBackupFile"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5)); XCTAssertFalse(choose.isEnabled)
        type(app.secureTextFields["backupPassword"], "fictional-backup-password")
        XCTAssertTrue(choose.isEnabled); capture(app, "fictional-backup-restore-dark")
        choose.tap()
        let cancel = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Cancel")).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["confirmBackupRestore"].exists)
        capture(app, "fictional-explicit-restore-files-picker")
        cancel.tap()
        XCTAssertTrue(app.buttons["closeBackup"].waitForExistence(timeout: 5)); app.buttons["closeBackup"].tap()
        closeSettings(app)
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10)); XCTAssertTrue(app.buttons["import"].isEnabled)
        app.terminate()
    }
    func testNativeMergePreviewConfirmationAndWalletRemainUsable() {
        let app = launch(); app.buttons["restoreBackup"].tap()
        let fixture = app.buttons["useFictionalBackup"]
        XCTAssertTrue(fixture.waitForExistence(timeout: 10)); fixture.tap()
        let confirm = app.buttons["confirmBackupRestore"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 30)); XCTAssertTrue(confirm.isEnabled)
        XCTAssertTrue(app.staticTexts["Existing receipts skipped"].exists)
        XCTAssertTrue(app.staticTexts["Differing versions skipped"].exists)
        XCTAssertTrue(app.staticTexts["New custom wallets"].exists)
        XCTAssertTrue(app.staticTexts["Return dates to restore"].exists)
        XCTAssertTrue(app.staticTexts["Already handled"].exists)
        XCTAssertEqual(confirm.label, "Restore new data"); capture(app, "fictional-merge-preview")
        confirm.tap()
        let message = app.staticTexts["backupMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 20))
        XCTAssertTrue(message.label.contains("Restored 1 receipt")); XCTAssertTrue(message.label.contains("Kept 1"))
        XCTAssertTrue(message.label.contains("Added 1 custom wallet"))
        let close = app.buttons["closeBackup"]; XCTAssertTrue(close.isEnabled); capture(app, "fictional-merge-complete")
        close.tap(); closeSettings(app)
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10)); XCTAssertTrue(app.buttons["import"].isEnabled)
        app.buttons["browseTitle"].tap()
        app.buttons["openReturnDeadlines"].tap()
        XCTAssertTrue(app.buttons["Handled"].waitForExistence(timeout: 10))
        app.buttons["Handled"].tap()
        let handled = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'returnDeadlineReceipt-'")).firstMatch
        XCTAssertTrue(handled.waitForExistence(timeout: 10))
        XCTAssertTrue(handled.label.contains("Handled"))
        app.navigationBars["Return deadlines"].buttons.firstMatch.tap()
        let restoredWallet = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                              "walletTile-", "Fictional Grocery")).firstMatch
        XCTAssertTrue(restoredWallet.waitForExistence(timeout: 10))
        restoredWallet.tap()
        XCTAssertTrue(app.staticTexts["1 saved"].waitForExistence(timeout: 10))
        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        XCTAssertTrue(app.buttons["receipt-3"].waitForExistence(timeout: 30))
        app.terminate()
    }
    func testCancelPreparedRestoreKeepsWalletUsable() {
        let app = launch(); app.buttons["restoreBackup"].tap()
        let fixture = app.buttons["useFictionalBackup"]
        XCTAssertTrue(fixture.waitForExistence(timeout: 10)); fixture.tap()
        XCTAssertTrue(app.buttons["confirmBackupRestore"].waitForExistence(timeout: 30))
        app.buttons["closeBackup"].tap(); closeSettings(app)
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10)); XCTAssertTrue(app.buttons["import"].isEnabled)
        XCTAssertFalse(app.buttons["receipt-3"].exists); app.terminate()
    }
    func testNativeLocalFileSaveAndExplicitSelectionProducesDuplicatePreview() {
        let app = launch(); app.buttons["exportBackup"].tap()
        type(app.secureTextFields["backupPassword"], "fictional-backup-password")
        type(app.secureTextFields["backupPasswordConfirmation"], "fictional-backup-password")
        app.buttons["chooseBackupDestination"].tap()
        let save = app.buttons["DOCPicker.actionButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 30))
        // Files may reopen the local Sliplet folder from the PDF import tests.
        let localFolder = app.staticTexts["P29 Scanned Receipt"].firstMatch
        let inSliplet = localFolder.exists || app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "P29 Scanned Receipt")).firstMatch.exists
        XCTAssertTrue(app.staticTexts["On My iPhone"].exists || inSliplet)
        XCTAssertTrue(save.isEnabled)
        let name = "P205-fictional-" + String(UUID().uuidString.prefix(8))
        let filename = app.textFields["DOCPicker.filenameTextField"]
        XCTAssertTrue(filename.waitForExistence(timeout: 8))
        let old = filename.value as? String ?? "Sliplet-backup"
        filename.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        filename.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + name)
        capture(app, "fictional-local-export-destination")
        save.tap()
        let message = app.staticTexts["backupMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 15)); XCTAssertTrue(message.label.contains("Encrypted backup saved"))
        app.buttons["closeBackup"].tap()
        XCTAssertTrue(app.buttons["closeBackup"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Last export"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["restoreBackup"].isHittable); app.buttons["restoreBackup"].tap()
        XCTAssertTrue(app.buttons["chooseBackupFile"].waitForExistence(timeout: 10))
        type(app.secureTextFields["backupPassword"], "fictional-backup-password")
        app.buttons["chooseBackupFile"].tap()
        // New exports are not automatically in the system's Recents list. Browse the explicit local location.
        XCTAssertTrue(app.buttons["Browse"].waitForExistence(timeout: 10)); app.buttons["Browse"].tap()
        let file = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        if !file.waitForExistence(timeout: 3) {
            let location = app.staticTexts["On My iPhone"]
            XCTAssertTrue(location.waitForExistence(timeout: 10)); location.tap()
            if inSliplet && !file.waitForExistence(timeout: 2) {
                // The wallet underneath the picker also has a Sliplet heading.
                let folder = app.staticTexts.matching(NSPredicate(
                    format: "label == %@ AND identifier != %@", "Sliplet", "walletHeading"
                )).firstMatch
                XCTAssertTrue(folder.waitForExistence(timeout: 5))
                folder.tap()
            }
        }
        XCTAssertTrue(file.waitForExistence(timeout: 15)); capture(app, "fictional-explicit-local-backup-selection")
        file.tap()
        XCTAssertTrue(app.staticTexts["Restore preview"].waitForExistence(timeout: 30))
        let add = app.buttons["confirmBackupRestore"]
        XCTAssertTrue(add.exists); XCTAssertFalse(add.isEnabled); XCTAssertTrue(add.label.contains("0"))
        capture(app, "fictional-files-roundtrip-duplicate-preview")
        app.buttons["closeBackup"].tap(); closeSettings(app)
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10)); XCTAssertTrue(app.buttons["import"].isEnabled)
        app.terminate()
    }
    func testFilesRestoreAddsMissingShoppingItemAndItsReceiptLink() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty", "--t05-light"]
        app.launch()
        XCTAssertTrue(app.staticTexts["A place for your receipts"].waitForExistence(timeout: 30))
        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "purchase-history", "--t05-light", "--p1004-price-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["3 saved"].waitForExistence(timeout: 30))
        let receipt = app.buttons.matching(NSPredicate(format: "identifier MATCHES %@ AND label CONTAINS %@",
                                                       "receipt-[0-9]+", "2026-10-07")).firstMatch
        XCTAssertTrue(receipt.isHittable)
        receipt.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.10)).tap()
        let line = app.scrollViews["detailScreen"].buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paperLine-'")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        line.tap()
        let add = app.buttons["addPurchaseToShoppingList"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let reference = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                         "shoppingPurchaseReference-", "Oct 7, 2026")).firstMatch
        XCTAssertTrue(reference.waitForExistence(timeout: 10))
        let key = String(reference.identifier.dropFirst("shoppingPurchaseReference-".count))
        let restoredReference = app.buttons["shoppingPurchaseReference-" + key]
        let shoppingItem = app.buttons["shoppingItem-" + key]
        app.buttons["closeShoppingList"].tap()
        app.buttons["applyFocusedCorrection"].tap()
        app.buttons["back"].tap()

        openBackupSettings(app)
        app.buttons["exportBackup"].tap()
        type(app.secureTextFields["backupPassword"], "fictional-backup-password")
        type(app.secureTextFields["backupPasswordConfirmation"], "fictional-backup-password")
        app.buttons["chooseBackupDestination"].tap()
        let save = app.buttons["DOCPicker.actionButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 30))
        let name = "P2804-fictional-" + String(UUID().uuidString.prefix(8))
        let filename = app.textFields["DOCPicker.filenameTextField"]
        XCTAssertTrue(filename.exists)
        let old = filename.value as? String ?? "Sliplet-backup"
        filename.coordinate(withNormalizedOffset: .init(dx: 0.95, dy: 0.5)).tap()
        filename.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + name)
        save.tap()
        let message = app.staticTexts["backupMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 15))
        XCTAssertTrue(message.label.contains("Encrypted backup saved"))
        app.buttons["closeBackup"].tap()
        closeSettings(app)

        let open = app.buttons["openShoppingList"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        XCTAssertTrue(shoppingItem.waitForExistence(timeout: 10))
        let start = shoppingItem.coordinate(withNormalizedOffset: .init(dx: 0.88, dy: 0.5))
        let end = shoppingItem.coordinate(withNormalizedOffset: .init(dx: 0.28, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
        let delete = app.buttons["deleteShoppingItem"]
        XCTAssertTrue(delete.waitForExistence(timeout: 8))
        delete.tap()
        XCTAssertTrue(shoppingItem.waitForNonExistence(timeout: 10))
        app.buttons["closeShoppingList"].tap()

        openBackupSettings(app)
        app.buttons["restoreBackup"].tap()
        type(app.secureTextFields["backupPassword"], "fictional-backup-password")
        app.buttons["chooseBackupFile"].tap()
        XCTAssertTrue(app.buttons["Browse"].waitForExistence(timeout: 10))
        app.buttons["Browse"].tap()
        let file = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        if !file.waitForExistence(timeout: 3) {
            let location = app.staticTexts["On My iPhone"]
            XCTAssertTrue(location.waitForExistence(timeout: 10))
            location.tap()
        }
        XCTAssertTrue(file.waitForExistence(timeout: 15))
        file.tap()
        let confirm = app.buttons["confirmBackupRestore"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 30))
        XCTAssertTrue(confirm.isEnabled)
        XCTAssertEqual(confirm.label, "Add 1 shopping item")
        if !confirm.isHittable { app.swipeUp() }
        XCTAssertTrue(confirm.isHittable)
        capture(app, "Shopping item restore preview")
        confirm.tap()
        XCTAssertTrue(message.waitForExistence(timeout: 20))
        XCTAssertTrue(message.label.contains("Restored 0 receipts"))
        XCTAssertTrue(message.label.contains("Added 1 shopping item"))
        app.buttons["closeBackup"].tap()
        closeSettings(app)

        open.tap()
        XCTAssertTrue(restoredReference.waitForExistence(timeout: 10))
        XCTAssertTrue(restoredReference.label.contains("6.17 / each"), restoredReference.label)
        capture(app, "Restored shopping list with purchase reference")
        restoredReference.tap()
        let highlighted = app.descendants(matching: .any)["historyHighlightedPurchase"].firstMatch
        XCTAssertTrue(highlighted.waitForExistence(timeout: 10))
        XCTAssertTrue(highlighted.isHittable)
        XCTAssertTrue(highlighted.label.contains("TEST ITEM"))
        app.buttons["historyReceiptOriginal"].tap()
        XCTAssertTrue(app.images["purchaseOriginalRaster"].waitForExistence(timeout: 10))
    }

    func testSwipeDismissPreparedRestoreClearsStateBeforeExportReopens() {
        let app = launch(); app.buttons["restoreBackup"].tap()
        let fixture = app.buttons["useFictionalBackup"]
        XCTAssertTrue(fixture.waitForExistence(timeout: 10)); fixture.tap()
        XCTAssertTrue(app.buttons["confirmBackupRestore"].waitForExistence(timeout: 30))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(app.buttons["exportBackup"].waitForExistence(timeout: 10)); app.buttons["exportBackup"].tap()
        XCTAssertTrue(app.secureTextFields["backupPasswordConfirmation"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["confirmBackupRestore"].exists)
        XCTAssertFalse(app.buttons["chooseBackupDestination"].isEnabled)
        app.buttons["closeBackup"].tap(); closeSettings(app)
        XCTAssertTrue(app.buttons["import"].isEnabled); app.terminate()
    }
    func testBackgroundWhileFilesPickerOpenRevokesOldSessionAndClearsPassword() {
        let app = launch(); app.buttons["restoreBackup"].tap()
        type(app.secureTextFields["backupPassword"], "fictional-backup-password")
        app.buttons["chooseBackupFile"].tap()
        XCTAssertTrue(app.buttons["Browse"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home); app.activate()
        XCTAssertTrue(app.buttons["walletSettings"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["confirmBackupRestore"].exists)
        openBackupSettings(app); app.buttons["restoreBackup"].tap()
        XCTAssertTrue(app.buttons["chooseBackupFile"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["chooseBackupFile"].isEnabled)
        app.buttons["closeBackup"].tap(); closeSettings(app)
        XCTAssertTrue(app.buttons["import"].isEnabled); app.terminate()
    }
    func testBackgroundDiscardsPasswordAndReturnsToUsableWallet() {
        let app = launch(); app.buttons["exportBackup"].tap()
        type(app.secureTextFields["backupPassword"], "fictional-password-to-clear")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["walletSettings"].waitForExistence(timeout: 20))
        openBackupSettings(app); app.buttons["exportBackup"].tap()
        let field = app.secureTextFields["backupPassword"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["chooseBackupDestination"].isEnabled)
        capture(app, "fictional-backup-after-background-password-cleared")
        app.buttons["closeBackup"].tap(); closeSettings(app)
        XCTAssertTrue(app.buttons["import"].isEnabled); app.terminate()
    }
}
