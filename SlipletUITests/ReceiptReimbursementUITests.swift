import XCTest

@MainActor final class ReceiptReimbursementUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testTagReportPreviewAndNativeFilesSave() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "search", "--start-in-search", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let receipt = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                       "searchReceipt-", "FICTIONAL CORNER MART")).firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 25))
        receipt.tap()
        let options = app.buttons["receiptOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 12))
        options.tap()
        app.buttons["openReceiptTags"].tap()
        let name = app.textFields["receiptNewTag"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Fictional expenses")
        let saveTag = app.buttons["saveReceiptTags"]
        saveTag.tap()
        XCTAssertTrue(saveTag.waitForNonExistence(timeout: 12))
        app.buttons["back"].tap()

        let filters = app.buttons["searchFilters"]
        XCTAssertTrue(filters.waitForExistence(timeout: 12))
        filters.tap()
        let tag = app.buttons["searchTagFilter"]
        XCTAssertTrue(tag.waitForExistence(timeout: 10))
        tag.tap()
        app.buttons["Fictional expenses"].tap()
        let export = app.buttons["openReimbursementExport"]
        for _ in 0..<4 {
            if export.exists && export.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(export.isHittable)
        XCTAssertEqual(export.label, "Export")
        export.tap()

        let save = app.buttons["saveReimbursementZIP"]
        XCTAssertTrue(save.waitForExistence(timeout: 15))
        capture(app, "Reimbursement export preview")
        let count = app.descendants(matching: .any)["reimbursementCount"].firstMatch
        XCTAssertTrue(count.exists)
        XCTAssertEqual(count.value as? String, "1")
        save.tap()
        let nativeSave = app.buttons["DOCPicker.actionButton"]
        XCTAssertTrue(nativeSave.waitForExistence(timeout: 20))
        let fileName = app.textFields["DOCPicker.filenameTextField"]
        XCTAssertTrue(fileName.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue((fileName.value as? String)?.contains("Sliplet-Reimbursement") == true)
        // The native Files export sheet’s Cancel button is not exposed on this runtime.
        let grabber = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.085))
        let bottom = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.85))
        grabber.press(forDuration: 0.1, thenDragTo: bottom)
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 12))

        save.tap()
        XCTAssertTrue(nativeSave.waitForExistence(timeout: 20))
        guard selectLocalDestination(app) else { return }
        capture(app, "Reimbursement ZIP in Files")
        nativeSave.tap()
        XCTAssertTrue(app.staticTexts["reimbursementMessage"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["reimbursementMessage"].label, "Reimbursement package saved.")
    }

    func testExportCheckedUntaggedReceiptsAndKeepSelectionOnReturn() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "search", "--start-in-search", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let query = app.searchFields.firstMatch
        XCTAssertTrue(query.waitForExistence(timeout: 25))
        query.tap()
        query.typeText("0\n")

        let select = app.buttons["selectSearchReceipts"]
        let matches = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "searchMatch-"))
        let corner = matches.matching(NSPredicate(format: "label CONTAINS %@", "FICTIONAL CORNER MART")).firstMatch
        let grove = matches.matching(NSPredicate(format: "label CONTAINS %@", "FICTIONAL GROVE")).firstMatch
        XCTAssertTrue(corner.waitForExistence(timeout: 12))
        select.tap()
        let export = app.buttons["exportSearchSelection"]
        XCTAssertTrue(export.waitForExistence(timeout: 10))
        XCTAssertFalse(export.isEnabled)
        corner.tap()
        grove.tap()
        XCTAssertTrue(app.navigationBars["2 selected"].exists)
        XCTAssertTrue(export.isEnabled)
        capture(app, "Selected receipts export action")
        XCTAssertEqual(export.label, "Export")
        export.tap()

        let close = app.buttons["closeSelectedReimbursement"]
        XCTAssertTrue(close.waitForExistence(timeout: 12))
        let count = app.descendants(matching: .any)["reimbursementCount"].firstMatch
        XCTAssertTrue(count.exists)
        XCTAssertEqual(count.value as? String, "2")
        capture(app, "Selected receipts reimbursement preview")
        app.buttons["Combined PDF"].tap()
        app.buttons["previewReimbursementPDF"].tap()
        XCTAssertTrue(app.buttons["saveReimbursementPDF"].waitForExistence(timeout: 20))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(app.navigationBars["2 selected"].waitForExistence(timeout: 10))
        XCTAssertTrue(corner.isSelected)
        XCTAssertTrue(grove.isSelected)

        export.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 12), app.debugDescription)
        app.buttons["ZIP + CSV"].tap()
        let save = app.buttons["saveReimbursementZIP"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.tap()
        let nativeSave = app.buttons["DOCPicker.actionButton"]
        XCTAssertTrue(nativeSave.waitForExistence(timeout: 20))
        guard selectLocalDestination(app) else { return }
        nativeSave.tap()
        let message = app.staticTexts["reimbursementMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 15))
        XCTAssertEqual(message.label, "Reimbursement package saved.")
        close.tap()
        XCTAssertTrue(app.navigationBars["2 selected"].waitForExistence(timeout: 10))
    }

    // Files can reopen in a previously used folder. Keep test exports on the simulator.
    private func selectLocalDestination(_ app: XCUIApplication) -> Bool {
        let local = app.staticTexts["On My iPhone"].firstMatch
        let location = app.cells["DOC.sidebar.item.On My iPhone"].firstMatch
        if !local.waitForExistence(timeout: 2) {
            let bar = app.navigationBars.containing(.button, identifier: "DOCPicker.actionButton").firstMatch
            let back = bar.buttons.firstMatch
            if back.exists && back.isHittable && back.frame.midX < app.frame.width * 0.2 { back.tap() }
            _ = local.waitForExistence(timeout: 3)
        }
        if location.exists && location.isHittable { location.tap() }
        guard local.waitForExistence(timeout: 5), !(location.exists && location.isHittable) else {
            capture(app, "Unexpected Files destination")
            XCTFail("Could not select On My iPhone in Files")
            return false
        }
        return true
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
