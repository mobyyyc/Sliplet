import XCTest

@MainActor final class ReceiptNoteUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testSaveSearchAndClearReceiptNote() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "one", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let receipt = app.buttons["receipt-0"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 25))
        receipt.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.12)).tap()
        let options = app.buttons["receiptOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 15))
        options.tap()
        app.buttons["openReceiptNote"].tap()
        let editor = app.textViews["receiptNoteText"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        let note = "Fictional reimbursement for the studio"
        editor.tap()
        editor.typeText(note)
        app.navigationBars["Receipt note"].swipeDown()
        XCTAssertTrue(editor.exists, "Pulling down must not discard a changed note.")
        XCTAssertEqual(editor.value as? String, note)
        app.buttons["saveReceiptNote"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 10))

        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        let search = app.buttons["receiptSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        search.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("reimbursement\n")
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "searchMatch-")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertTrue(result.label.contains(note))
        result.tap()
        let summary = app.buttons["receiptNoteSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 12))
        XCTAssertEqual(summary.value as? String, note)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Search result receipt note"
        attachment.lifetime = .keepAlways
        add(attachment)

        summary.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        app.navigationBars["Receipt note"].swipeDown()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5), "Unchanged notes should still dismiss.")
        summary.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        app.buttons["clearReceiptNote"].tap()
        app.buttons["Cancel"].tap()
        XCTAssertEqual(summary.value as? String, note)

        summary.tap()
        app.buttons["clearReceiptNote"].tap()
        app.buttons["saveReceiptNote"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 10))
        app.buttons["back"].tap()
        XCTAssertTrue(result.waitForNonExistence(timeout: 10))
    }
}
