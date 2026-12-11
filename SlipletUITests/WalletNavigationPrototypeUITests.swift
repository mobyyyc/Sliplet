import XCTest

final class WalletNavigationPrototypeUITests: XCTestCase {
    @MainActor
    func testWalletOverviewOpensEitherWalletAndRetainsCurrentSelection() {
        let app = launch()
        let picker = app.buttons["prototypeWalletPicker"]
        waitForWallet("All Receipts", picker: picker)
        picker.tap()
        let all = app.buttons["prototypeWallet-all"]
        let favorites = app.buttons["prototypeWallet-favorites"]
        XCTAssertTrue(all.waitForExistence(timeout: 8))
        XCTAssertTrue(all.label.contains("36 receipts"))
        XCTAssertTrue(favorites.label.contains("4 receipts"))
        XCTAssertTrue(app.buttons["prototypeWallet-groceries"].isHittable)
        XCTAssertTrue(app.buttons["prototypeWallet-trip"].isHittable)
        capture("Wallets overview", app: app)

        favorites.tap()
        waitForWallet("Favorites", picker: picker)
        capture("Favorites wallet", app: app)
        let titleStart = picker.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        let titleEnd = titleStart.withOffset(CGVector(dx: 175, dy: 0))
        titleStart.press(forDuration: 0.05, thenDragTo: titleEnd)
        waitForWallet("All Receipts", picker: picker)
        picker.tap()
        XCTAssertTrue(favorites.waitForExistence(timeout: 8))
        app.buttons["prototypeWallet-trip"].tap()
        waitForWallet("Vancouver Trip", picker: picker)
        XCTAssertTrue(pocket(app).label.contains("12 receipts"))
        picker.tap()
        XCTAssertTrue(all.waitForExistence(timeout: 8))
    }

    @MainActor
    func testPocketSwipesRestoreScrollAndReceiptsKeepTheirNativeActions() throws {
        let app = launch()
        let picker = app.buttons["prototypeWalletPicker"]
        waitForWallet("All Receipts", picker: picker)
        let leather = pocket(app)
        XCTAssertTrue(leather.waitForExistence(timeout: 8))
        let dragStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.28))
        let dragEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.53, dy: 0.62))
        dragStart.press(forDuration: 0.05, thenDragTo: dragEnd)
        waitForWallet("All Receipts", picker: picker)

        let papers = app.buttons.matching(NSPredicate(format: "identifier MATCHES %@", "receipt-[0-9]+"))
        let visiblePaper = try XCTUnwrap(papers.allElementsBoundByIndex.first {
            $0.isHittable && $0.frame.minY > 170 && $0.frame.minY + 50 < leather.frame.minY
        })
        let paper = app.buttons[visiblePaper.identifier]
        let originalY = paper.frame.minY

        swipePocket(leather, left: true)
        waitForWallet("Favorites", picker: picker)
        swipePocket(leather, left: false)
        waitForWallet("All Receipts", picker: picker)
        XCTAssertTrue(paper.waitForExistence(timeout: 8))
        XCTAssertEqual(paper.frame.minY, originalY, accuracy: 6)

        let left = paper.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.14))
        let paperY = paper.frame.minY + paper.frame.height * 0.14 - app.frame.minY
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: paperY / app.frame.height))
        left.press(forDuration: 0.05, thenDragTo: right, withVelocity: .default, thenHoldForDuration: 0.2)
        let archived = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "35 receipts"), object: leather)
        wait(for: [archived], timeout: 10)
        waitForWallet("All Receipts", picker: picker)
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "wallet-navigation"]
        app.launch()
        return app
    }

    @MainActor
    private func pocket(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["prototypeLeatherPocket"].firstMatch
    }

    @MainActor
    private func waitForWallet(_ name: String, picker: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label == %@", name), object: picker)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed, file: file, line: line)
    }

    @MainActor
    private func swipePocket(_ element: XCUIElement, left: Bool) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.82 : 0.18, dy: 0.50))
        let end = element.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.15 : 0.85, dy: 0.50))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    @MainActor
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
