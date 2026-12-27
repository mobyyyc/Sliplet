import XCTest
import Vision

/// Every launch explicitly selects the isolated fictional preview store. Never open normal receipts/Photos.
@MainActor final class ReceiptSearchUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    private func launch(_ mode: String = "search", flags: [String] = ["--t05-light"]) -> XCUIApplication {
        let app = XCUIApplication(); app.launchArguments = ["--t05-synthetic-preview", mode, "--start-in-search"] + flags
        app.launch(); XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 60)); reveal(app.staticTexts["searchResultCount"], app: app); return app
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "T07-" + name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func search(_ query: String, app: XCUIApplication) {
        let field = app.searchFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap()
        if let text = field.value as? String, !text.isEmpty, text != "Merchant, item or code" {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: text.count))
        }
        field.typeText(query + "\n")
        reveal(app.staticTexts["searchResultCount"], app: app)
    }
    private func matches(_ app: XCUIApplication) -> XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'searchMatch-'")) }
    private func receipts(_ app: XCUIApplication) -> XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'searchReceipt-'")) }
    private func returnToResults(_ app: XCUIApplication) {
        app.buttons["back"].tap(); XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
        // Returning restores the opened result, which can be below the summary at large text sizes.
        let count = app.staticTexts["searchResultCount"]
        for _ in 0..<14 {
            if count.exists && count.isHittable && count.frame.minY > safeTop(app) { break }
            app.swipeDown()
        }
        XCTAssertTrue(count.isHittable)
    }
    private func safeTop(_ app: XCUIApplication) -> CGFloat {
        let navigation = app.navigationBars.firstMatch
        return navigation.exists ? max(70, navigation.frame.maxY + 8) : 80
    }
    private func reveal(_ element: XCUIElement, app: XCUIApplication) {
        for _ in 0..<14 {
            if element.exists && element.isHittable && element.frame.midY > safeTop(app) && element.frame.midY < app.frame.height - 30 { return }
            let above = element.exists && element.frame.midY < safeTop(app)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.3 : 0.7)).press(forDuration: 0.05,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.7 : 0.3)))
        }
        if !element.isHittable {
            capture(app, "fictional-unreachable-control")
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "T07-fictional-unreachable-tree"; tree.lifetime = .keepAlways; add(tree)
        }
        XCTAssertTrue(element.isHittable)
    }
    func testLongSearchReceiptKeepsOriginalAvailableAsHistoryScrollsWithPaper() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "long-wallet", "--t05-light", "--search-long-paper"]
        app.launch()
        let readyPaper = app.buttons.matching(NSPredicate(format: "identifier MATCHES %@ AND label CONTAINS '382.54'", "receipt-[0-9]+" )).firstMatch
        XCTAssertTrue(readyPaper.waitForExistence(timeout: 60))
        app.buttons["receiptSearch"].tap()
        search("milk", app: app)
        let first = matches(app).firstMatch
        reveal(first, app: app); first.tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 10))
        let share = app.buttons["openReceiptShare"]
        XCTAssertTrue(share.isHittable)
        share.tap()
        XCTAssertTrue(app.images["receiptShareImage"].waitForExistence(timeout: 10))
        app.buttons["Close"].tap()
        let original = app.buttons["original"]
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["walletHeading"].exists, "Search detail must not mount the home wallet")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'receipt-'" )).count, 0)
        let status = app.images["receiptReviewedMark"]
        XCTAssertGreaterThan(status.frame.minY, original.frame.maxY, "The match context must not cover the status")
        capture(app, "history-detail-top")
        let originalY = original.frame.minY
        let history = app.buttons["searchPurchaseHistory"]
        XCTAssertTrue(history.isHittable)
        let historyY = history.frame.minY
        let footer = app.descendants(matching: .any)["receiptPaperTotal"]
        reveal(footer, app: app)
        XCTAssertTrue(footer.isHittable, "The whole long receipt must remain scrollable")
        XCTAssertTrue(original.isHittable)
        XCTAssertEqual(original.frame.minY, originalY, accuracy: 2)
        XCTAssertTrue(!history.isHittable || history.frame.minY < historyY - 100,
                      "The purchase history action must travel with the matched row")
        let row = app.scrollViews["detailScreen"].buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paperLine-'"))
            .allElementsBoundByIndex.last { $0.isHittable && $0.frame.midY < app.buttons["edit"].frame.minY - 20 }
        guard let row else { return XCTFail("Expected a visible saved line") }
        let position = row.frame.midY
        row.tap()
        let done = app.buttons["applyFocusedCorrection"]
        XCTAssertEqual(done.label, "Done"); done.tap()
        XCTAssertEqual(row.frame.midY, position, accuracy: 4)
        capture(app, "history-detail-bottom")
        original.tap(); XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10))
        app.buttons["sourceDone"].tap()
        returnToResults(app)
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, "milk", "Returning preserves the search")
        // Receipt-level results use the same reading view even without a match context.
        let query = app.searchFields.firstMatch
        query.tap()
        query.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "milk".count) + "\n")
        let receipt = receipts(app).firstMatch; reveal(receipt, app: app); receipt.tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["original"].exists)
        XCTAssertFalse(app.buttons["searchPurchaseHistory"].exists)
        XCTAssertFalse(app.staticTexts["walletHeading"].exists)
        reveal(app.descendants(matching: .any)["receiptPaperTotal"], app: app)
        returnToResults(app); app.terminate()
    }
    func testSearchJumpsToTheExactLateItemAndKeepsItEditable() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "long-wallet", "--search-long-paper", "--t05-dark"]
        app.launch()
        let searchButton = app.buttons["receiptSearch"]
        XCTAssertTrue(searchButton.waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["3 saved"].waitForExistence(timeout: 30))
        searchButton.tap()
        let query = app.searchFields.firstMatch
        XCTAssertTrue(query.waitForExistence(timeout: 10))
        query.tap()
        query.typeText("TEST GROCERY 30")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        let match = matches(app).matching(NSPredicate(format: "label CONTAINS %@", "TEST GROCERY 30")).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 12))
        XCTAssertTrue(match.isHittable)
        let identifier = match.identifier
        match.tap()
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        let matchedRow = app.scrollViews["detailScreen"].buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'paperLine-' AND value == 'Search match'")).firstMatch
        let history = app.buttons["searchPurchaseHistory"]
        let visibleMatch = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            matchedRow.isHittable && history.isHittable && history.frame.maxY < app.buttons["edit"].frame.minY
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [visibleMatch], timeout: 12), .completed)
        XCTAssertTrue(matchedRow.label.contains("TEST GROCERY 30"), matchedRow.label)
        XCTAssertEqual(app.buttons.matching(identifier: "original").count, 1)
        XCTAssertGreaterThanOrEqual(history.frame.minY, matchedRow.frame.maxY)
        capture(app, "Late-search-match-with-purchase-history")
        let position = matchedRow.frame.minY
        history.tap()
        XCTAssertTrue(app.navigationBars["Purchase history"].waitForExistence(timeout: 10))
        app.buttons["closePurchaseHistory"].tap()
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        XCTAssertEqual(matchedRow.frame.minY, position, accuracy: 4)
        matchedRow.tap()
        XCTAssertTrue(app.buttons["editSavedLine"].waitForExistence(timeout: 10))
        app.buttons["applyFocusedCorrection"].tap()
        XCTAssertTrue(matchedRow.isHittable)
        app.buttons["back"].tap()
        XCTAssertTrue(app.buttons[identifier].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons[identifier].isHittable)
        XCTAssertEqual(query.value as? String, "TEST GROCERY 30")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.terminate()
    }

    func testFictionalImageImportReviewSplitShareSearchAndEvidence() throws {
        let app = XCUIApplication(); app.launchArguments = ["--t05-synthetic-preview", "search-import", "--t05-light"]
        app.launch(); XCTAssertTrue(app.buttons["searchDemoImport"].waitForExistence(timeout: 30)); app.buttons["searchDemoImport"].tap()
        XCTAssertTrue(app.buttons["saveDraft"].waitForExistence(timeout: 30)); XCTAssertFalse(app.buttons["finishSave"].isEnabled)
        let merchantRow = app.scrollViews["paperReview"].buttons["reviewPaperMerchant"]
        XCTAssertTrue(merchantRow.waitForExistence(timeout: 10))
        reveal(merchantRow, app: app); merchantRow.tap()
        let merchant = app.textFields["focusedMerchant"]
        XCTAssertTrue(merchant.waitForExistence(timeout: 10))
        merchant.tap(); merchant.typeText("SYNTHETIC CORNER")
        let keyboardDone = app.buttons["focusedKeyboardDone"]
        if keyboardDone.exists { keyboardDone.tap() }
        app.buttons["applyFocusedCorrection"].tap()
        let correctedMerchant = app.scrollViews["paperReview"].staticTexts["receiptPaperMerchant"]
        XCTAssertTrue(correctedMerchant.waitForExistence(timeout: 10))
        XCTAssertEqual(correctedMerchant.label, "SYNTHETIC CORNER")
        app.buttons["original"].tap(); XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10)); app.buttons["sourceDone"].tap()
        if !app.buttons["finishSave"].isEnabled {
            capture(app, "fictional-import-finish-gate")
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "T07-fictional-import-review-tree"; tree.lifetime = .keepAlways; add(tree)
        }
        XCTAssertTrue(app.buttons["finishSave"].isEnabled); app.buttons["finishSave"].tap()
        XCTAssertTrue(app.buttons["splitOpen"].waitForExistence(timeout: 10)); app.buttons["splitOpen"].tap()
        app.buttons["splitAddPerson"].tap()
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        let item = app.buttons["splitItem-0"]; reveal(item, app: app); item.tap()
        app.buttons["splitBatchApply"].tap()
        XCTAssertTrue(app.buttons["splitFinalize"].isEnabled); app.buttons["splitFinalize"].tap()
        let copy = app.buttons["splitCopy"]; reveal(copy, app: app); copy.tap()
        XCTAssertTrue(app.staticTexts["splitCopied"].waitForExistence(timeout: 10)); XCTAssertTrue(app.staticTexts["splitExactTotal"].label.contains("12.34"))
        let share = app.buttons["splitShare"]; reveal(share, app: app); share.tap(); capture(app, "fictional-import-native-share")
        let systemCopy = app.cells.matching(NSPredicate(format: "label == 'Copy'")).firstMatch
        XCTAssertTrue(systemCopy.waitForExistence(timeout: 10)); systemCopy.tap(); app.buttons["splitDone"].tap()
        app.buttons["back"].tap(); XCTAssertTrue(app.buttons["receiptSearch"].waitForExistence(timeout: 10)); app.buttons["receiptSearch"].tap()
        search("item", app: app); XCTAssertEqual(app.staticTexts["searchResultCount"].label, "1 receipt")
        let match = matches(app).firstMatch; reveal(match, app: app); match.tap()
        XCTAssertTrue(app.buttons["original"].waitForExistence(timeout: 10)); app.buttons["original"].tap()
        XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10)); capture(app, "fictional-import-search-original")
        app.buttons["sourceDone"].tap(); app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light"]; app.launch()
        XCTAssertTrue(app.buttons["receiptSearch"].waitForExistence(timeout: 30)); app.buttons["receiptSearch"].tap(); search("item", app: app)
        XCTAssertEqual(app.staticTexts["searchResultCount"].label, "1 receipt"); reveal(matches(app).firstMatch, app: app); matches(app).firstMatch.tap()
        let split = app.buttons["splitOpen"]
        XCTAssertTrue(split.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: split)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        split.tap()
        reveal(app.buttons["splitCopy"], app: app); XCTAssertTrue(app.buttons["splitCopy"].exists); capture(app, "fictional-import-restarted-split"); app.terminate()
    }
    func testNativeCurrentRawSKUUnparsedAndRemovedEvidenceNavigation() throws {
        let app = launch(); XCTAssertEqual(app.staticTexts["searchResultCount"].label, "3 receipts")
        search("mlk", app: app); XCTAssertTrue(matches(app).firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(matches(app).firstMatch.label.contains("Organic milk")); capture(app, "original-description-results")
        reveal(matches(app).firstMatch, app: app); matches(app).firstMatch.tap(); let original = app.buttons["original"]
        XCTAssertTrue(original.waitForExistence(timeout: 10)); original.tap()
        XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10)); capture(app, "linked-original-evidence")
        app.buttons["sourceDone"].tap(); returnToResults(app)
        for (query, label) in [("milk", "Organic milk"), ("old 123456", "Organic milk"), ("fennel", "Original text only"), ("removed apples", "Original text only")] {
            search(query, app: app); let match = matches(app).firstMatch
            reveal(match, app: app); XCTAssertTrue(match.waitForExistence(timeout: 10)); XCTAssertTrue(match.label.contains(label), match.label)
            if query == "milk" {
                XCTAssertTrue(match.label.hasPrefix("FICTIONAL CORNER MART"))
                XCTAssertTrue(match.label.contains("Item total"))
                XCTAssertTrue(match.label.contains("CAD"))
                XCTAssertTrue(match.label.contains("1.23"))
                XCTAssertFalse(match.label.contains("3.23"))
                XCTAssertFalse(receipts(app).firstMatch.exists)
                capture(app, "item-merchant-and-price")
            }
            if query == "old 123456" {
                XCTAssertTrue(match.label.contains("Original code OLD-123456"), match.label)
            }
            if query == "removed apples" || query == "fennel" {
                XCTAssertFalse(match.label.contains("CAD")); capture(app, query == "fennel" ? "unparsed-source-result" : "removed-original-result")
                match.tap(); XCTAssertTrue(app.buttons["original"].waitForExistence(timeout: 10))
                XCTAssertFalse(app.buttons["searchPurchaseHistory"].exists)
                XCTAssertFalse(app.staticTexts["CAD 0.99"].exists)
                if query == "fennel" {
                    app.buttons["searchMatchDetails"].tap()
                    XCTAssertTrue(app.navigationBars["Match details"].waitForExistence(timeout: 10))
                    app.navigationBars["Match details"].buttons["Done"].tap()
                    app.buttons["original"].tap()
                    XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10))
                    app.buttons["sourceDone"].tap()
                }
                returnToResults(app)
            }
        }
        search("corner mart", app: app)
        let merchant = receipts(app).firstMatch
        reveal(merchant, app: app)
        XCTAssertTrue(merchant.label.contains("Receipt total"), merchant.label)
        XCTAssertTrue(merchant.label.contains("3.23"), merchant.label)
        XCTAssertFalse(matches(app).firstMatch.exists)
        capture(app, "merchant-receipt-total")
        app.terminate(); app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light"]; app.launch()
        XCTAssertTrue(app.buttons["receiptSearch"].waitForExistence(timeout: 30)); app.buttons["receiptSearch"].tap()
        search("milk", app: app); XCTAssertEqual(app.staticTexts["searchResultCount"].label, "3 receipts"); app.terminate()
    }
    func testNativeEditArchiveIncludeRestoreDeleteAndRelaunch() throws {
        let app = launch(); search("milk", app: app); reveal(matches(app).firstMatch, app: app); matches(app).firstMatch.tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 10)); app.buttons["edit"].tap()
        let name = app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'lineName-' AND value == 'Organic milk'")).firstMatch
        reveal(name, app: app); name.tap(); name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Organic milk".count) + "Fictional coffee")
        if app.buttons["keyboardDone"].exists { app.buttons["keyboardDone"].tap() }
        app.buttons["saveDraft"].tap(); XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 10)); returnToResults(app)
        search("coffee", app: app); XCTAssertEqual(app.staticTexts["searchResultCount"].label, "1 receipt")
        reveal(matches(app).firstMatch, app: app); matches(app).firstMatch.tap(); XCTAssertTrue(app.buttons["receiptOptions"].waitForExistence(timeout: 10))
        app.buttons["receiptOptions"].tap(); app.buttons["Archive receipt"].tap()
        XCTAssertTrue(app.staticTexts["searchResultCount"].waitForExistence(timeout: 10)); XCTAssertEqual(app.staticTexts["searchResultCount"].label, "0 receipts")
        app.buttons["searchFilters"].tap()
        let include = app.switches["searchIncludeArchived"]; reveal(include, app: app); include.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["applySearchFilters"].tap()
        XCTAssertEqual(app.staticTexts["searchResultCount"].label, "1 receipt"); capture(app, "included-archive")
        reveal(matches(app).firstMatch, app: app); matches(app).firstMatch.tap(); app.buttons["receiptOptions"].tap(); app.buttons["Unarchive receipt"].tap()
        XCTAssertTrue(app.staticTexts["searchResultCount"].waitForExistence(timeout: 10)); reveal(matches(app).firstMatch, app: app); matches(app).firstMatch.tap()
        app.buttons["receiptOptions"].tap(); app.buttons["delete"].tap(); app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["edit"].exists); app.buttons["receiptOptions"].tap(); app.buttons["delete"].tap(); app.buttons["Move to Recently Deleted"].tap()
        XCTAssertTrue(app.staticTexts["searchResultCount"].waitForExistence(timeout: 10)); XCTAssertEqual(app.staticTexts["searchResultCount"].label, "0 receipts")
        app.terminate(); app.launchArguments = ["--t05-synthetic-preview", "resume", "--t05-light"]; app.launch()
        XCTAssertTrue(app.buttons["receiptSearch"].waitForExistence(timeout: 30)); app.buttons["receiptSearch"].tap()
        search("coffee", app: app); XCTAssertEqual(app.staticTexts["searchResultCount"].label, "0 receipts"); app.terminate()
    }
    func testSparseHistoryOpensOrganizationPreview() {
        let app = launch(flags: ["--t05-light", "--p3807-current"])
        search("milk", app: app)
        let match = matches(app).firstMatch
        reveal(match, app: app)
        match.tap()
        let history = app.buttons["searchPurchaseHistory"]
        reveal(history, app: app)
        history.tap()
        let organize = app.buttons["organizePurchases"]
        reveal(organize, app: app)
        organize.tap()
        XCTAssertTrue(app.buttons["organizeScope"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["organizeScope"].label.contains("All wallets"), app.buttons["organizeScope"].debugDescription)
        let find = app.buttons["findPurchaseMatches"]
        reveal(find, app: app)
        find.tap()
        XCTAssertTrue(app.descendants(matching: .any)["purchaseMatchCount"].waitForExistence(timeout: 10))
        let review = app.buttons["reviewPurchaseGroups"]
        reveal(review, app: app)
        review.tap()
        let apply = app.buttons["applyPurchaseGroups"]
        XCTAssertTrue(apply.waitForExistence(timeout: 8))
        XCTAssertFalse(apply.isEnabled)
        let decision = app.buttons.matching(identifier: "purchaseGroupDecision").firstMatch
        reveal(decision, app: app)
        decision.tap()
        app.buttons["Same product"].tap()
        XCTAssertTrue(apply.isEnabled)
        apply.tap()
        let undo = app.buttons["undoPurchaseGroups"]
        reveal(undo, app: app)
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 8))
        app.navigationBars["Organize purchases"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Purchase history"].waitForExistence(timeout: 10))
    }

    func testCaptureDateFindsOnlyUndatedReceipt() {
        let app = launch()
        app.buttons["searchFilters"].tap()
        let mode = app.buttons["filterDateMode"]
        reveal(mode, app: app)
        mode.tap()
        app.buttons["Capture date (undated)"].tap()
        XCTAssertTrue(app.datePickers["filterStartDate"].exists)
        XCTAssertTrue(app.datePickers["filterEndDate"].exists)
        app.buttons["applySearchFilters"].tap()
        let result = receipts(app).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertEqual(receipts(app).count, 1)
        XCTAssertTrue(result.label.contains("FICTIONAL HARBOR"))
        XCTAssertTrue(result.label.contains("Captured"))
    }

    func testCompactFiltersResetAndReturnToResult() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "search-large", "--t05-light"]
        app.launch()
        let searchButton = app.buttons["receiptSearch"]
        XCTAssertTrue(searchButton.waitForExistence(timeout: 30))
        searchButton.tap()
        let count = app.staticTexts["searchResultCount"]
        let seeded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '500 receipts'"), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [seeded], timeout: 60), .completed)
        XCTAssertFalse(app.buttons["searchMerchantFilter"].exists)
        let summary = app.buttons["searchFilterSummary"]
        XCTAssertFalse(summary.exists)
        search("苹果", app: app)
        app.buttons["searchFilters"].tap()
        app.buttons["searchMerchantFilter"].tap(); app.buttons["FICTIONAL GROVE"].tap()
        capture(app, "P1403-native-filter-panel")
        app.buttons["applySearchFilters"].tap()
        XCTAssertFalse(app.buttons["searchMerchantFilter"].exists)
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertTrue((summary.value as? String)?.contains("FICTIONAL GROVE") == true)
        capture(app, "P1106-compact-filters")
        for _ in 0..<3 { app.swipeUp(velocity: .slow) }
        let visible = matches(app).allElementsBoundByIndex.filter {
            $0.isHittable && $0.frame.midY > app.frame.midY - 100 && $0.frame.midY < app.frame.midY + 100
        }
        guard let target = visible.first else { return XCTFail("Expected a visible result midway through the filtered list") }
        let identifier = target.identifier
        let resultY = target.frame.minY
        capture(app, "P2304-filtered-position-before-open")
        let preview = app.buttons["viewOriginal-" + identifier]
        XCTAssertTrue(preview.isHittable)
        preview.tap()
        XCTAssertTrue(app.buttons["sourceZoomIn"].waitForExistence(timeout: 10))
        app.buttons["sourceDone"].tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons[identifier].frame.minY, resultY, accuracy: 4)
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, "苹果")
        XCTAssertTrue((summary.value as? String)?.contains("FICTIONAL GROVE") == true)
        target.tap()
        XCTAssertTrue(app.buttons["back"].waitForExistence(timeout: 10)); app.buttons["back"].tap()
        XCTAssertTrue(app.buttons[identifier].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons[identifier].isHittable)
        XCTAssertEqual(app.buttons[identifier].frame.minY, resultY, accuracy: 4)
        capture(app, "P2304-filtered-position-after-return")
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, "苹果")
        XCTAssertFalse(app.buttons["searchMerchantFilter"].exists)
        XCTAssertTrue((summary.value as? String)?.contains("FICTIONAL GROVE") == true)
        let filterFrame = summary.frame
        XCTAssertTrue(app.frame.contains(filterFrame))
        // Tap the visible bar while still in the middle of the list. Do not let XCTest
        // scroll a potentially covered control into view before the tap.
        app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: filterFrame.midX - app.frame.minX, dy: filterFrame.midY - app.frame.minY)
        ).tap()
        XCTAssertTrue(app.navigationBars["Active filters"].waitForExistence(timeout: 10))
        let clear = app.buttons["searchClearFilters"]
        XCTAssertTrue(clear.isHittable)
        clear.tap()
        let reset = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '500 receipts'"), object: app.staticTexts["searchResultCount"])
        XCTAssertEqual(XCTWaiter.wait(for: [reset], timeout: 5), .completed)
        XCTAssertTrue(summary.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.searchFields.firstMatch.value as? String, "苹果")
        app.terminate()
    }

    func testNativeFiveHundredBrowseFiltersUnicodeAndSource() throws {
        let app = launch("search-large"); XCTAssertEqual(app.staticTexts["searchResultCount"].label, "500 receipts")
        capture(app, "500-history")
        for _ in 0..<4 { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(receipts(app).firstMatch.exists); capture(app, "500-scrolled-history")
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }
        search("苹果", app: app); XCTAssertEqual(app.staticTexts["searchResultCount"].label, "500 receipts"); capture(app, "500-unicode-results")
        app.buttons["searchFilters"].tap()
        let store = app.buttons["searchMerchantFilter"]; reveal(store, app: app); store.tap(); app.buttons["FICTIONAL GROVE"].tap()
        let date = app.buttons["filterDateMode"]
        reveal(date, app: app); date.tap()
        app.buttons["Month"].tap()
        let month = app.buttons["searchMonthFilter"]; reveal(month, app: app); month.tap(); app.buttons["September 2026"].tap()
        app.buttons["applySearchFilters"].tap()
        XCTAssertEqual(app.staticTexts["searchResultCount"].label, "167 receipts"); capture(app, "500-filtered-results")
        let match = matches(app).firstMatch; reveal(match, app: app); match.tap()
        XCTAssertTrue(app.buttons["original"].waitForExistence(timeout: 10)); app.buttons["original"].tap()
        XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10)); app.buttons["sourceDone"].tap(); returnToResults(app)
        app.terminate()
    }
    func testLargeTextReducedMotionDarkSearchAndStructuralAccessibility() throws {
        let app = launch(flags: ["--t05-large-text", "--t05-reduce-motion", "--t05-opaque", "--t05-contrast", "--search-long-merchant"])
        search("creme", app: app); XCTAssertEqual(app.staticTexts["searchResultCount"].label, "3 receipts")
        let match = matches(app).firstMatch; reveal(match, app: app); capture(app, "large-dark-search")
        XCTAssertGreaterThanOrEqual(match.frame.height, 44)
        XCTAssertLessThan(match.frame.height, app.frame.height * 0.75, "A long merchant should leave room for the matching purchase")
        XCTAssertTrue(match.label.hasPrefix("FICTIONAL NORTHLINE"), match.label)
        XCTAssertTrue(match.label.contains("Item total"), match.label)
        XCTAssertTrue(match.label.contains("2.00"), match.label)
        match.tap()
        XCTAssertTrue(app.buttons["edit"].waitForExistence(timeout: 10))
        let original = app.buttons["original"]
        XCTAssertTrue(original.isHittable)
        let history = app.buttons["searchPurchaseHistory"]
        reveal(history, app: app); XCTAssertGreaterThanOrEqual(history.frame.height, 44)
        let shopping = app.buttons["searchBuyAgain"]
        reveal(shopping, app: app)
        XCTAssertGreaterThanOrEqual(shopping.frame.height, 44)
        XCTAssertTrue(shopping.isHittable)
        XCTAssertFalse(history.frame.intersects(shopping.frame))
        for id in ["splitOpen", "detailSetReturn", "edit"] {
            let control = app.buttons[id]
            XCTAssertTrue(control.isHittable, id)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44, id)
            if id != "edit" {
                XCTAssertEqual(control.frame.width, control.frame.height, accuracy: 1, id)
                XCTAssertLessThanOrEqual(control.frame.height, 56, id)
            }
            XCTAssertLessThanOrEqual(control.frame.maxX, app.frame.maxX, id)
        }
        capture(app, "large-dark-inline-purchase-history")
        let status = app.images["receiptReviewedMark"]
        reveal(status, app: app)
        XCTAssertTrue(status.exists)
        let merchant = app.descendants(matching: .any)["detailScreen"].staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'FICTIONAL '")).firstMatch
        XCTAssertTrue(merchant.exists)
        XCTAssertTrue(status.isHittable)
        XCTAssertGreaterThan(status.frame.minY, original.frame.maxY,
                             "Scrolling to the receipt header keeps the corner checkmark clear of the toolbar")
        XCTAssertGreaterThanOrEqual(status.frame.minY, merchant.frame.minY - 2)
        XCTAssertLessThanOrEqual(status.frame.maxY, merchant.frame.maxY + 2,
                                "The reviewed mark belongs inside the receipt header")
        XCTAssertEqual(status.label, "Finished and saved")
        XCTAssertFalse(app.staticTexts["Reviewed"].exists)
        capture(app, "large-dark-receipt-header")
        original.tap(); XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10)); app.buttons["sourceDone"].tap()
        returnToResults(app); app.terminate()
        let regular = launch(); search("milk", app: regular)
        try regular.performAccessibilityAudit(for: [.elementDetection, .hitRegion, .sufficientElementDescription]) { issue in
            print("P3_FICTIONAL_AX " + issue.detailedDescription + " element=" + (issue.element?.debugDescription ?? "none"))
            return false
        }
        capture(regular, "search-structure-audit"); regular.terminate()
    }
}
