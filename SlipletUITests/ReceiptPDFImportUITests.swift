import XCTest

@MainActor final class ReceiptPDFImportUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testTextReceiptSelectedFromFiles() {
        checkFile(named: "P29 Text Receipt", merchant: "COSTCO")
    }

    func testScannedReceiptSelectedFromFiles() {
        checkFile(named: "P29 Scanned Receipt", merchant: "NO FRILLS")
    }

    private func checkFile(named file: String, merchant: String) {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty", "--t05-light", "--p2901-pdf-fixtures"]
        app.launch()
        let importButton = app.buttons["import"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 15))
        importButton.tap()
        app.buttons["Files"].tap()

        let document = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", file)).firstMatch
        if !document.waitForExistence(timeout: 3) {
            let onPhone = app.cells["DOC.sidebar.item.On My iPhone"].firstMatch
            if !onPhone.exists {
                let browse = app.buttons["Browse"].firstMatch
                if browse.exists && browse.isHittable { browse.tap() }
            }
            if onPhone.waitForExistence(timeout: 5) { onPhone.tap() }
            let folder = app.staticTexts["Sliplet"].firstMatch
            if folder.waitForExistence(timeout: 5) && folder.isHittable { folder.tap() }
        }
        guard document.waitForExistence(timeout: 10) else {
            XCTFail("PDF fixture missing from Files: \(app.debugDescription)")
            return
        }
        document.tap()
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 2), open.isHittable { open.tap() }

        let save = app.buttons["saveDraft"]
        XCTAssertTrue(save.waitForExistence(timeout: 25), "Files import needs to enter receipt review")
        let original = app.buttons["original"]
        XCTAssertTrue(original.isEnabled)
        original.tap()
        XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Original PDF"].exists)
        app.buttons["Printed text"].tap()
        XCTAssertTrue(app.staticTexts[merchant].waitForExistence(timeout: 10))
        app.buttons["sourceDone"].tap()
        let finish = app.buttons["finishSave"]
        XCTAssertTrue(finish.isEnabled, "Fictional totals must reconcile in the normal review")
        finish.tap()
        let detail = app.descendants(matching: .any)["detailScreen"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 15))

        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light"]
        app.launch()
        let receipt = app.buttons["receipt-0"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 15))
        receipt.tap()
        XCTAssertTrue(detail.waitForExistence(timeout: 15))
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        XCTAssertTrue(original.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        original.tap()
        XCTAssertTrue(app.buttons["Original PDF"].waitForExistence(timeout: 10))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = file + " original after relaunch"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
