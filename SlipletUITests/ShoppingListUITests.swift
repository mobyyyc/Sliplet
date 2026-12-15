import XCTest

@MainActor final class ShoppingListUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ mode: String, flags: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", mode] + flags
        if mode == "wallet-months" { app.launchEnvironment["SLIPLET_PREVIEW_COUNT"] = "8" }
        app.launch()
        let ready = app.staticTexts[mode == "wallet-months" ? "8 saved" : "A place for your receipts"]
        XCTAssertTrue(ready.waitForExistence(timeout: 45))
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private func openList(_ app: XCUIApplication) {
        let entrance = app.buttons["openShoppingList"]
        XCTAssertTrue(entrance.waitForExistence(timeout: 10))
        XCTAssertTrue(entrance.isHittable)
        XCTAssertTrue(app.buttons["import"].isHittable)
        entrance.tap()
        let bar = app.navigationBars["Shopping List"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        let add = app.buttons["addShoppingItem"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: add)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
    }

    private func add(_ name: String, to app: XCUIApplication) {
        app.buttons["addShoppingItem"].tap()
        let field = app.textFields["shoppingItemName"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["saveShoppingItem"].isEnabled)
        field.tap()
        field.typeText(name)
        app.buttons["saveShoppingItem"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10))
    }

    private func button(_ id: String, label: String, app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: id).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func revealDeletion(for item: XCUIElement, app: XCUIApplication) -> XCUIElement {
        let start = item.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5))
        let end = item.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
        let delete = app.buttons["deleteShoppingItem"]
        XCTAssertTrue(delete.waitForExistence(timeout: 8))
        return delete
    }

    func testManualAddEditCheckRelaunchAndUndoRemoval() {
        let flags = ["--t05-light"]
        var app = launch("empty", flags: flags)
        openList(app)
        let name = "Rolled oats " + UUID().uuidString.prefix(4)
        add(name, to: app)
        let edit = button("editShoppingItem", label: "Edit " + name, app: app)
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        XCTAssertEqual(edit.value as? String, "Quantity 1")
        edit.tap()
        let quantity = app.textFields["shoppingItemQuantity"]
        XCTAssertTrue(quantity.waitForExistence(timeout: 10))
        quantity.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        // Type into the focused field even when Simulator uses a hardware keyboard.
        quantity.typeText(XCUIKeyboardKey.delete.rawValue + "0")
        XCTAssertEqual(quantity.value as? String, "0")
        XCTAssertFalse(app.buttons["saveShoppingItem"].isEnabled)
        quantity.typeText(XCUIKeyboardKey.delete.rawValue + "3")
        app.navigationBars["Edit Item"].swipeDown()
        XCTAssertEqual(quantity.value as? String, "3")
        app.buttons["saveShoppingItem"].tap()
        XCTAssertTrue(quantity.waitForNonExistence(timeout: 10))
        XCTAssertEqual(edit.value as? String, "Quantity 3")
        let item = button("shoppingItem", label: name, app: app)
        XCTAssertEqual(item.value as? String, "To buy")
        item.tap()
        let checked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Checked'"), object: item)
        XCTAssertEqual(XCTWaiter.wait(for: [checked], timeout: 10), .completed)
        capture(app, "Checked item before relaunch")
        app.terminate()

        app = launch("resume", flags: flags)
        openList(app)
        let reopened = button("shoppingItem", label: name, app: app)
        XCTAssertTrue(reopened.waitForExistence(timeout: 10))
        XCTAssertEqual(reopened.value as? String, "Checked")
        XCTAssertEqual(button("editShoppingItem", label: "Edit " + name, app: app).value as? String, "Quantity 3")
        reopened.tap()
        let toBuy = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'To buy'"), object: reopened)
        XCTAssertEqual(XCTWaiter.wait(for: [toBuy], timeout: 10), .completed)
        capture(app, "Reopened shopping list")

        revealDeletion(for: reopened, app: app).tap()
        XCTAssertTrue(reopened.waitForNonExistence(timeout: 10))
        let undo = app.buttons["undoShoppingItemRemoval"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        undo.tap()
        XCTAssertTrue(reopened.waitForExistence(timeout: 10))
        XCTAssertEqual(reopened.value as? String, "To buy")
        XCTAssertEqual(button("editShoppingItem", label: "Edit " + name, app: app).value as? String, "Quantity 3")
        revealDeletion(for: reopened, app: app).tap()
        XCTAssertTrue(reopened.waitForNonExistence(timeout: 10))
        app.buttons["closeShoppingList"].tap()
        XCTAssertTrue(app.buttons["import"].isHittable)
    }

    func testLargestTextMakesShoppingListAndWalletControlsReachable() {
        let app = launch("wallet-months", flags: ["--t05-dark", "--t05-large-text", "--t05-reduce-motion"])
        XCTAssertTrue(app.buttons["walletPurchaseOverview"].isHittable)
        XCTAssertTrue(app.buttons["latestReceipt"].isHittable)
        capture(app, "Shopping List wallet entry at largest text")
        openList(app)
        let name = "Lemons " + UUID().uuidString.prefix(4)
        add(name, to: app)
        let item = button("shoppingItem", label: name, app: app)
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(item.frame.height, 62)
        XCTAssertTrue(item.isHittable)
        capture(app, "Shopping List at largest text")
        revealDeletion(for: item, app: app).tap()
        XCTAssertTrue(item.waitForNonExistence(timeout: 10))
    }
}
