import XCTest

@MainActor final class ReceiptPDFImportUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testTextReceiptSelectedFromFiles() {
        checkFile(named: "P29 Text Receipt", merchant: "COSTCO")
    }

    func testScannedReceiptSelectedFromFiles() {
        checkFile(named: "P29 Scanned Receipt", merchant: "NO FRILLS")
    }

    func testSharePartialTextPDFFromFilesAndFinishReceipt() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty", "--t05-light", "--p2901-pdf-fixtures"]
        app.launch()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 15))

        let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        files.launch()
        let document = files.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "P29 Partial Text")).firstMatch
        if !document.waitForExistence(timeout: 3) {
            let onPhone = files.cells["DOC.sidebar.item.On My iPhone"].firstMatch
            if !onPhone.exists {
                let browse = files.buttons["Browse"].firstMatch
                if browse.exists && browse.isHittable { browse.tap() }
            }
            if onPhone.waitForExistence(timeout: 5) { onPhone.tap() }
            let folder = files.staticTexts["Sliplet"].firstMatch
            if folder.waitForExistence(timeout: 5) && folder.isHittable { folder.tap() }
        }
        guard document.waitForExistence(timeout: 10) else {
            XCTFail("Fictional PDF missing in Files: \(files.debugDescription)")
            return
        }
        // The filename itself enters rename mode. Open the PDF using its thumbnail.
        document.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0))
            .withOffset(CGVector(dx: 0, dy: -35)).tap()
        let preview = XCUIApplication(bundleIdentifier: "com.apple.Preview")
        let host = files.buttons["Share"].firstMatch.waitForExistence(timeout: 4) ? files : preview
        let share = host.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Share")).firstMatch
        guard share.waitForExistence(timeout: 10) else {
            XCTFail("Missing PDF share button: \(host.debugDescription)")
            return
        }
        share.tap()

        let extensionButton = host.cells.matching(NSPredicate(format: "label == %@", "Sliplet")).firstMatch
        if !extensionButton.waitForExistence(timeout: 4) {
            let appRow = host.scrollViews.allElementsBoundByIndex.first {
                $0.cells.matching(identifier: "shareCell").count > 0
            }
            if let appRow { appRow.swipeLeft(velocity: .fast) }
            let more = host.cells.matching(NSPredicate(format: "label == %@", "More")).firstMatch
            if !extensionButton.exists && more.exists && more.isHittable { more.tap() }
        }
        guard extensionButton.waitForExistence(timeout: 10) else {
            XCTFail("Sliplet was absent from the native share sheet: \(host.debugDescription)")
            return
        }
        extensionButton.tap()
        let add = host.buttons["Add for review"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        XCTAssertTrue(host.staticTexts["Added for review"].waitForExistence(timeout: 12))
        capture(host, name: "PDF share confirmed in Files")
        host.buttons["Done"].firstMatch.tap()

        app.activate()
        let next = app.buttons["reviewNextSharedReceipt"]
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        next.tap()
        let finish = app.buttons["finishSave"]
        XCTAssertTrue(finish.waitForExistence(timeout: 25))
        XCTAssertTrue(finish.isEnabled, "The scanned item rows and total must reconcile")
        finish.tap()
        let detail = app.descendants(matching: .any)["detailScreen"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 15))
        app.buttons["original"].tap()
        XCTAssertTrue(app.buttons["Original PDF"].waitForExistence(timeout: 10))
        capture(app, name: "Shared PDF original from saved receipt")
        app.buttons["Printed text"].tap()
        let item = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "APPLES")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 8), "This line only exists as scan pixels")
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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
