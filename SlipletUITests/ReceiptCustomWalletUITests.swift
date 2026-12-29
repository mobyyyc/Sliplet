import XCTest

@MainActor
final class ReceiptCustomWalletUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testShelfKeepsWalletOptionsSeparateFromOpening() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet-months", "--p3004-rule-wallets", "--t05-dark"]
        app.launch()
        let picker = app.buttons["browseTitle"]
        waitForTitle("All Receipts", picker)
        capture("Dark wallet page indicator", app: app)
        picker.tap()
        let all = app.buttons["walletTile-all"]
        let favorites = app.buttons["walletTile-favorites"]
        XCTAssertTrue(all.waitForExistence(timeout: 10))
        XCTAssertTrue(all.isSelected)
        XCTAssertEqual(all.frame.minY, favorites.frame.minY, accuracy: 1)
        XCTAssertTrue(app.buttons["openReturnDeadlines"].isHittable)
        capture("Dark shelf", app: app)
        favorites.tap()
        waitForTitle("Favorites", picker)
        picker.tap()
        XCTAssertTrue(favorites.waitForExistence(timeout: 10))
        XCTAssertTrue(favorites.isSelected)
        app.buttons["walletOptions-favorites"].tap()
        XCTAssertTrue(app.buttons["Customize"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Delete wallet"].exists)
    }

    func testShelfWithLongNamesAndAccessibilityText() {
        let app = launch()
        let picker = app.buttons["browseTitle"]
        waitForTitle("All Receipts", picker)
        picker.tap()
        app.buttons["createWallet"].tap()
        let name = app.textFields["walletName"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        let title = "Weekend Groceries and Household Supplies"
        name.tap()
        name.typeText(title)
        app.buttons["saveWallet"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        XCTAssertEqual(picker.label.lowercased(), title.lowercased())
        picker.tap()
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS[c] %@", "walletTile-", title)).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(tile.frame.maxY, app.buttons["openReturnDeadlines"].frame.minY)
        capture("Long title", app: app)
        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light", "--t05-large-text"]
        app.launch()
        waitForTitle("All Receipts", picker)
        picker.tap()
        let all = app.buttons["walletTile-all"]
        XCTAssertTrue(all.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(all.frame.maxY, app.buttons["walletTile-favorites"].frame.minY)
        capture("Accessible shelf", app: app)
    }

    func testMaterialPreviewInDarkModeAndLargeText() {
        let app = XCUIApplication()
        for large in [false, true] {
            app.launchArguments = ["--t05-synthetic-preview", "search", "--t05-dark"]
                + (large ? ["--t05-large-text", "--t05-reduce-motion"] : [])
            app.launch()
            let picker = app.buttons["browseTitle"]
            waitForTitle("All Receipts", picker)
            picker.tap()
            app.buttons["walletOptions-all"].tap()
            app.buttons["Customize"].tap()
            let save = app.buttons["saveWalletAppearance"]
            XCTAssertTrue(save.waitForExistence(timeout: 5))
            XCTAssertFalse(save.isEnabled)
            if large {
                capture("Large material preview", app: app)
                for _ in 0..<4 where !app.buttons["Cream"].isHittable { app.swipeUp() }
                app.buttons["Cream"].tap()
                XCTAssertTrue(app.buttons["Cream"].isSelected)
            } else {
                XCTAssertTrue(app.buttons["Automatic"].isSelected)
                app.buttons["White"].tap()
                XCTAssertTrue(app.buttons["White"].isSelected)
                capture("Dark material preview", app: app)
            }
            XCTAssertTrue(save.isEnabled)
            app.buttons["Cancel"].tap()
            app.terminate()
        }
    }

    func testIndependentWalletAppearance() {
        let app = launch()
        let picker = app.buttons["browseTitle"]
        waitForTitle("All Receipts", picker)
        picker.tap()
        func customize(_ scope: String) {
            let options = app.buttons["walletOptions-" + scope]
            XCTAssertTrue(options.waitForExistence(timeout: 5))
            options.tap()
            app.buttons["Customize"].tap()
            XCTAssertTrue(app.buttons["saveWalletAppearance"].waitForExistence(timeout: 5))
        }
        customize("favorites")
        app.buttons["Ivory"].tap()
        app.buttons["Cream"].tap()
        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.lifetime = .keepAlways
        add(preview)
        app.buttons["saveWalletAppearance"].tap()
        customize("all")
        XCTAssertTrue(app.buttons["Brown"].isSelected)
        app.buttons["Charcoal"].tap()
        app.buttons["Cancel"].tap()
        customize("all")
        XCTAssertFalse(app.buttons["Charcoal"].isSelected)
        app.buttons["Cancel"].tap()
        customize("favorites")
        XCTAssertTrue(app.buttons["Ivory"].isSelected)
        XCTAssertTrue(app.buttons["Cream"].isSelected)
    }

    func testWalletTrackCancelsAndPagesInBothDirections() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "search", "--p43-populated"]
        app.launch()
        let picker = app.buttons["browseTitle"]
        waitForTitle("All Receipts", picker)
        func drag(_ distance: CGFloat) {
            let pocket = app.otherElements["walletPocket"]
            XCTAssertTrue(pocket.waitForExistence(timeout: 5))
            let start = pocket.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.47))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(.init(dx: distance, dy: 0)),
                        withVelocity: .slow, thenHoldForDuration: 0.15)
        }
        XCTAssertEqual(picker.value as? String, "Wallet 1 of 2")
        drag(-45)
        waitForTitle("All Receipts", picker)
        drag(-155)
        waitForTitle("Favorites", picker)
        XCTAssertEqual(picker.value as? String, "Wallet 2 of 2")
        XCTAssertTrue(app.buttons["receipt-0"].waitForExistence(timeout: 5))
        drag(155)
        waitForTitle("All Receipts", picker)
        XCTAssertTrue(app.buttons["receipt-0"].waitForExistence(timeout: 5))
    }

    func testCreateAssignRenameAndReopenWalletFromHome() throws {
        let app = launch()
        let picker = app.buttons["browseTitle"]
        XCTAssertTrue(picker.waitForExistence(timeout: 15))
        picker.tap()
        XCTAssertTrue(app.buttons["walletTile-favorites"].waitForExistence(timeout: 10))
        app.buttons["createWallet"].tap()
        let name = app.textFields["walletName"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Weekend")
        app.buttons["saveWallet"].tap()
        waitForTitle("Weekend", picker)
        XCTAssertTrue(app.staticTexts["This wallet is empty"].waitForExistence(timeout: 10))

        app.buttons["receiptSearch"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("0\n")
        let select = app.buttons["selectSearchReceipts"]
        XCTAssertTrue(select.waitForExistence(timeout: 10))
        select.tap()
        app.buttons["selectAllSearchReceipts"].tap()
        XCTAssertTrue(app.navigationBars["3 selected"].exists, "Search should still span every wallet.")
        let corner = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "searchMatch-", "FICTIONAL CORNER MART")).firstMatch
        XCTAssertTrue(corner.waitForExistence(timeout: 8))
        corner.tap()
        app.buttons["organizeSearchSelection"].tap()
        app.buttons["addSelectionToWallet"].tap()
        let destination = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "assignWallet-")).firstMatch
        XCTAssertTrue(destination.waitForExistence(timeout: 10))
        destination.tap()
        app.buttons["saveWalletAssignment"].tap()
        XCTAssertTrue(app.navigationBars["2 selected"].waitForExistence(timeout: 10))
        app.buttons["cancelSearchReceiptSelection"].tap()
        app.navigationBars["Search"].buttons.firstMatch.tap()
        waitForTitle("Weekend", picker)

        picker.tap()
        let wallets = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "walletTile-"))
        let tile = wallets.matching(NSPredicate(format: "label CONTAINS %@", "Weekend")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(tile.label.contains("2 receipts"))
        let optionsID = tile.identifier.replacingOccurrences(of: "walletTile-", with: "walletOptions-")
        app.buttons[optionsID].tap()
        app.buttons["Edit wallet"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText(" Trip")
        let colors = app.descendants(matching: .any)["walletPresetColor"].firstMatch
        XCTAssertTrue(colors.waitForExistence(timeout: 8))
        colors.tap()
        app.buttons["Ivory"].tap()
        app.buttons["saveWallet"].tap()
        let renamed = wallets.matching(NSPredicate(format: "label CONTAINS %@", "Weekend Trip")).firstMatch
        XCTAssertTrue(renamed.waitForExistence(timeout: 10))
        XCTAssertTrue(renamed.label.contains("2 receipts"))

        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light"]
        app.launch()
        waitForTitle("All Receipts", picker)
        picker.tap()
        XCTAssertTrue(renamed.waitForExistence(timeout: 10))
        XCTAssertTrue(renamed.label.contains("2 receipts"))
        capture("Wallets after relaunch", app: app)
        renamed.tap()
        waitForTitle("Weekend Trip", picker)
        let pocket = app.otherElements["walletPocket"]
        XCTAssertTrue(pocket.waitForExistence(timeout: 8))
        let start = pocket.coordinate(withNormalizedOffset: .init(dx: 0.19, dy: 0.47))
        let end = pocket.coordinate(withNormalizedOffset: .init(dx: 0.83, dy: 0.47))
        start.press(forDuration: 0.05, thenDragTo: end)
        waitForTitle("Favorites", picker)
        let titleStart = picker.coordinate(withNormalizedOffset: .init(dx: 0.45, dy: 0.50))
        titleStart.press(forDuration: 0.05, thenDragTo: titleStart.withOffset(.init(dx: 175, dy: 0)))
        waitForTitle("All Receipts", picker)
    }

    func testStarAndCreateACollectionFromReceiptOptions() {
        let app = launch()
        let picker = app.buttons["browseTitle"]
        let search = app.buttons["receiptSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        search.tap()
        let receipt = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "searchReceipt-")).firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 15))
        receipt.tap()
        let options = app.buttons["receiptOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        options.tap()
        app.buttons["Star receipt"].tap()
        options.tap()
        app.buttons["addReceiptToWallet"].tap()
        app.buttons["createWalletForReceipts"].tap()
        let name = app.textFields["walletName"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Keep")
        app.buttons["saveWallet"].tap()
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        app.buttons["back"].tap()
        let searchNavigation = app.navigationBars["Search"]
        XCTAssertTrue(searchNavigation.waitForExistence(timeout: 8))
        searchNavigation.buttons.firstMatch.tap()
        waitForTitle("All Receipts", picker)
        picker.tap()
        let favorites = app.buttons["walletTile-favorites"]
        XCTAssertTrue(favorites.waitForExistence(timeout: 10))
        XCTAssertTrue(favorites.label.contains("1 receipt"))
        let keep = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "walletTile-", "Keep")).firstMatch
        XCTAssertTrue(keep.label.contains("1 receipt"))
        keep.tap()
        waitForTitle("Keep", picker)
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "search", "--t05-light", "--t05-reduce-motion"]
        app.launch()
        return app
    }

    private func waitForTitle(_ title: String, _ picker: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let state = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label == %@", title), object: picker)
        XCTAssertEqual(XCTWaiter.wait(for: [state], timeout: 12), .completed, file: file, line: line)
    }

    private func capture(_ title: String, app: XCUIApplication) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = title
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
