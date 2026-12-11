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
        XCTAssertTrue(fileName.exists)
        XCTAssertTrue((fileName.value as? String)?.contains("Sliplet-Reimbursement") == true)
        // The native Files export sheet’s Cancel button is not exposed on this runtime.
        let grabber = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.085))
        let bottom = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.85))
        grabber.press(forDuration: 0.1, thenDragTo: bottom)
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 12))

        save.tap()
        XCTAssertTrue(nativeSave.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["On My iPhone"].exists)
        capture(app, "Reimbursement ZIP in Files")
        nativeSave.tap()
        XCTAssertTrue(app.staticTexts["reimbursementMessage"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["reimbursementMessage"].label, "Reimbursement package saved.")
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
