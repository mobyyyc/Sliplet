import XCTest

/// Capture UI uses fictional bytes only, in the existing isolated synthetic store.
/// Hardware capture, permission prompt and focus/sharpness still require a physical iPhone.
@MainActor final class ReceiptCameraUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }
    private func launch(_ fixture: String? = nil, extra: [String] = [], quick: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty"] + extra
        if let fixture { app.launchArguments.append("--camera-fixture=" + fixture) }
        app.launch()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 15))
        app.buttons["import"].tap()
        if quick { app.buttons["quickCapture"].tap() }
        XCTAssertTrue(app.buttons["cameraCancel"].waitForExistence(timeout: 10))
        return app
    }
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); attachment.name = name
        attachment.lifetime = .keepAlways; add(attachment)
    }
    // Keep the baseline independent of the changing title of the wallet review shortcut.
    func testCaptureIntentWaitsForAppUnlock() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty", "--app-lock-fixture=retry",
                               "--camera-fixture=live", "--capture-intent"]
        app.launch()
        XCTAssertTrue(app.buttons["unlockApp"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["cameraShutter"].exists)
        app.buttons["unlockApp"].tap()
        XCTAssertTrue(app.buttons["cameraShutter"].waitForExistence(timeout: 15))
        app.buttons["cameraCancel"].tap()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 8))
    }

    func testCaptureIntentAndContinuousQuickCapture() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty", "--camera-fixture=series", "--capture-intent"]
        app.launch()
        XCTAssertTrue(app.buttons["quickCapture"].waitForExistence(timeout: 15))
        app.buttons["quickCapture"].tap()
        app.buttons["continuousCapture"].tap()
        for count in 1...2 {
            app.buttons["cameraShutter"].tap()
            XCTAssertTrue(app.staticTexts["\(count) kept"].waitForExistence(timeout: 10))
        }
        app.buttons["cameraCancel"].tap()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["cameraShutter"].exists)
        XCTAssertFalse(app.buttons["sendReceiptAI"].exists)
        let inbox = app.buttons["reviewInbox"]
        XCTAssertTrue(inbox.waitForExistence(timeout: 8))
        XCTAssertEqual(inbox.value as? String, "2 receipts")
        inbox.tap()
        XCTAssertTrue(app.buttons["sharedInboxReceipt-1"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["resumeImportFromSharedInbox"].exists)
    }

    func testContinuousCaptureSkipsDuplicate() {
        let app = launch("live", quick: true)
        app.buttons["continuousCapture"].tap()
        app.buttons["cameraShutter"].tap()
        XCTAssertTrue(app.staticTexts["1 kept"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["quickCapture"].exists)
        app.buttons["cameraShutter"].tap()
        XCTAssertTrue(app.staticTexts["Duplicate skipped"].waitForExistence(timeout: 10))
        app.buttons["cameraCancel"].tap()
        XCTAssertTrue(app.buttons["resumePendingImport"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["reviewInbox"].exists)
    }

    func testFirstDraftAndSecondCaptureBaseline() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty", "--camera-fixture=live"]
        app.launch()
        let add = app.buttons["import"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Tap + to scan a receipt or choose one from Photos or Files."].exists)
        let initial = add.frame
        capture("01-empty-wallet", app: app)

        func follow(_ id: String, to next: XCUIElement) {
            let button = app.buttons[id]
            XCTAssertTrue(button.isHittable)
            let start = ProcessInfo.processInfo.systemUptime
            button.tap()
            XCTAssertTrue(next.waitForExistence(timeout: 25))
            let milliseconds = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            print("P38-01 \(id) to next control including UI automation \(milliseconds)ms")
        }

        let shutter = app.buttons["cameraShutter"]
        follow("import", to: shutter)
        follow("cameraShutter", to: app.buttons["readLocal"])
        follow("readLocal", to: app.buttons["saveDraft"])
        let detail = app.descendants(matching: .any)["detailScreen"].firstMatch
        follow("saveDraft", to: detail)
        XCTAssertTrue(app.navigationBars["Draft saved"].exists)
        XCTAssertTrue(app.navigationBars["Receipt"].waitForExistence(timeout: 5))
        follow("back", to: add)
        let paper = app.buttons["receipt-0"]
        XCTAssertTrue(paper.waitForExistence(timeout: 10))
        let draft = app.buttons["savedDraftShortcut"]
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertEqual(draft.label, "To review")
        XCTAssertEqual(draft.value as? String, "1 saved draft")
        let saved = add.frame
        XCTAssertEqual(saved.midX, initial.midX, accuracy: 1)
        XCTAssertEqual(saved.midY, initial.midY, accuracy: 1)
        XCTAssertEqual(saved.width, initial.width, accuracy: 1)
        print("P38-01 add center delta \(Int(saved.midX - initial.midX))pt width \(Int(initial.width)) to \(Int(saved.width))pt")
        capture("02-wallet-with-draft", app: app)
        follow("import", to: shutter)
        XCTAssertFalse(app.staticTexts["cameraQueueNotice"].exists)
        // The simulator shutter returns the same bytes on both captures.
        follow("cameraShutter", to: app.buttons["continueDuplicatePhoto"])
        XCTAssertTrue(app.buttons["openSavedDuplicate"].exists)
        follow("continueDuplicatePhoto", to: app.buttons["readLocal"])
        app.buttons["back"].tap()
        app.buttons["pauseReceiptImport"].firstMatch.tap()
        let inbox = app.buttons["reviewInbox"]
        XCTAssertTrue(inbox.waitForExistence(timeout: 10))
        XCTAssertTrue(paper.exists)
        XCTAssertEqual(inbox.label, "To review")
        XCTAssertEqual(inbox.value as? String, "2 receipts")
        XCTAssertEqual(add.frame.midX, initial.midX, accuracy: 1)
        XCTAssertFalse(inbox.frame.intersects(add.frame))
        inbox.tap()
        XCTAssertTrue(app.buttons["resumeImportFromSharedInbox"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'savedDraft-'")).count, 1)
        XCTAssertFalse(app.buttons["sharedInboxReceipt-1"].exists)
        capture("03-paused-and-saved", app: app)
    }

    func testDirectEntryAndCancelledPickersKeepCameraMode() {
        let app = launch("live", quick: true)
        let shutter = app.buttons["cameraShutter"]
        let photos = app.buttons["Photo library"]
        let files = app.buttons["Files"]
        XCTAssertFalse(app.buttons["Take a photo"].exists)
        XCTAssertEqual(shutter.frame.midX, app.frame.midX, accuracy: 1)
        XCTAssertLessThan(photos.frame.maxX, shutter.frame.minX)
        XCTAssertGreaterThan(files.frame.minX, shutter.frame.maxX)
        for button in [photos, files] {
            XCTAssertTrue(button.isHittable)
            button.tap()
            if app.staticTexts["Private Access to Photos"].firstMatch.waitForExistence(timeout: 2) {
                app.buttons["Close"].firstMatch.tap()
            }
            let cancel = app.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 6))
            cancel.tap()
            XCTAssertTrue(shutter.waitForExistence(timeout: 6))
            XCTAssertEqual(app.buttons["quickCapture"].value as? String, "On")
        }
        app.buttons["cameraCancel"].tap()
        let add = app.buttons["import"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.doubleTap()
        XCTAssertTrue(shutter.waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["quickCapture"].value as? String, "Off")
        app.buttons["cameraCancel"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["resumePendingImport"].exists)
    }

    func testCaptureWithUnfinishedImportQueuesWithoutReplacement() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty", "--p805-upload-fixture", "--camera-fixture=live"]
        app.launch()
        let start = app.buttons["uploadFixture"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        start.tap()
        XCTAssertTrue(app.buttons["readLocal"].waitForExistence(timeout: 12))
        app.buttons["back"].tap()
        app.buttons["pauseReceiptImport"].firstMatch.tap()
        XCTAssertTrue(app.buttons["resumePendingImport"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["pendingImportOptions"].isHittable)
        app.buttons["import"].tap()
        let shutter = app.buttons["cameraShutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["quickCapture"].exists)
        XCTAssertTrue(app.staticTexts["cameraQueueNotice"].exists)
        shutter.tap()
        XCTAssertTrue(app.navigationBars["To review"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["sharedInboxReceipt-1"].exists)
        app.buttons["resumeImportFromSharedInbox"].tap()
        XCTAssertTrue(app.buttons["readLocal"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["cameraRetake"].exists)
    }

    func testFullQueueKeepsPausedImportAndOffersReview() {
        let app = XCUIApplication()
        app.launchArguments = ["--t05-synthetic-preview", "empty", "--p805-upload-fixture",
                               "--camera-fixture=live", "--camera-full-inbox"]
        app.launch()
        let inbox = app.buttons["reviewInbox"]
        XCTAssertTrue(inbox.waitForExistence(timeout: 20))
        XCTAssertEqual(inbox.value as? String, "8 receipts")
        app.buttons["uploadFixture"].tap()
        XCTAssertTrue(app.buttons["readLocal"].waitForExistence(timeout: 10))
        app.buttons["back"].tap()
        app.buttons["pauseReceiptImport"].firstMatch.tap()
        XCTAssertTrue(inbox.waitForExistence(timeout: 10))
        XCTAssertEqual(inbox.value as? String, "9 receipts")
        app.buttons["import"].tap()
        XCTAssertTrue(app.staticTexts["Receipt queue full"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["cameraShutter"].exists)
        app.buttons["cameraReviewQueue"].tap()
        XCTAssertTrue(app.navigationBars["To review"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["resumeImportFromSharedInbox"].exists)
        XCTAssertTrue(app.buttons["sharedInboxReceipt-1"].exists)
    }

    func testBackgroundWhileChoosingPhotosReturnsToWallet() {
        let app = launch("live")
        app.buttons["Photo library"].tap()
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["resumePendingImport"].exists)
        app.buttons["import"].tap()
        XCTAssertTrue(app.buttons["cameraShutter"].waitForExistence(timeout: 10))
    }

    func testSingleLibraryPhotoStillAsksForReaderInQuickMode() {
        let app = launch("live", quick: true)
        app.buttons["Photo library"].tap()
        let fixture = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,' AND label CONTAINS '2036'")).firstMatch
        XCTAssertTrue(fixture.waitForExistence(timeout: 15))
        fixture.tap()
        app.buttons["Add"].firstMatch.tap()
        XCTAssertTrue(app.buttons["readLocal"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["cameraRetake"].exists)
        XCTAssertFalse(app.buttons["saveDraft"].exists)
    }

    func testQuickCaptureReturnsToWalletAndOpensLocalReview() {
        let app = launch("live", quick: true)
        app.buttons["cameraShutter"].tap()
        let pending = app.buttons["resumePendingImport"]
        XCTAssertTrue(pending.waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Draft saved"].exists)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Review receipt"), object: pending)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 25), .completed)
        XCTAssertFalse(app.buttons["sendReceiptAI"].exists)
        pending.tap()
        XCTAssertTrue(app.buttons["saveDraft"].waitForExistence(timeout: 10))
        app.buttons["original"].tap()
        XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10))
    }

    func testRetakeUsePhotoOriginalAndSaveDraft() {
        let app = launch("live")
        XCTAssertTrue(app.staticTexts["Keep all four edges in view"].exists)
        XCTAssertTrue(app.buttons["cameraShutter"].isEnabled)
        capture("camera-guide", app: app)
        app.buttons["cameraShutter"].tap()
        XCTAssertTrue(app.buttons["readLocal"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["reviewScreen"].exists, "Capture must wait for explicit reading choice")
        capture("camera-photo-check", app: app)
        app.buttons["cameraRetake"].tap()
        XCTAssertTrue(app.buttons["cameraShutter"].waitForExistence(timeout: 10))
        app.buttons["cameraShutter"].tap()
        let local = app.buttons["readLocal"]
        XCTAssertTrue(local.waitForExistence(timeout: 10))
        local.tap()
        XCTAssertTrue(app.buttons["saveDraft"].waitForExistence(timeout: 25), "On-device reading should open review")
        XCTAssertFalse(app.buttons["finishSave"].isEnabled)
        app.buttons["original"].tap()
        XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10)); app.buttons["sourceDone"].tap()
        app.buttons["saveDraft"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["detailScreen"].waitForExistence(timeout: 15))
        app.buttons["back"].tap()
        XCTAssertTrue(app.buttons["receipt-0"].waitForExistence(timeout: 10))
        app.terminate(); app.launchArguments = ["--t05-synthetic-preview", "resume"]; app.launch()
        XCTAssertTrue(app.buttons["receipt-0"].waitForExistence(timeout: 15), "Camera draft and original must persist")
        app.buttons["receipt-0"].tap()
        XCTAssertTrue(app.buttons["original"].waitForExistence(timeout: 15)); app.buttons["original"].tap()
        XCTAssertTrue(app.buttons["sourceDone"].waitForExistence(timeout: 10))
    }
    func testCancelDiscardsPhotoAndBackgroundPreservesUnfinishedImport() {
        let app = launch("live")
        app.buttons["cameraShutter"].tap()
        XCTAssertTrue(app.buttons["readLocal"].waitForExistence(timeout: 10)); app.buttons["back"].tap(); app.buttons["Discard changes"].tap()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["receipt-0"].exists)
        app.buttons["import"].tap()
        XCTAssertTrue(app.buttons["cameraShutter"].waitForExistence(timeout: 10)); app.buttons["cameraShutter"].tap()
        XCTAssertTrue(app.buttons["readLocal"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home); app.activate()
        let resume = app.buttons["resumePendingImport"]
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["readLocal"].exists)
        XCTAssertFalse(app.buttons["receipt-0"].exists)
        resume.tap()
        XCTAssertTrue(app.buttons["readLocal"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.images["uploadImage"].waitForExistence(timeout: 10))
    }
    func testKeepForLaterReturnsToWalletAndPreservesThePhotoAfterRelaunch() {
        let app = launch("live")
        app.buttons["cameraShutter"].tap()
        let photo = app.images["uploadImage"]
        XCTAssertTrue(photo.waitForExistence(timeout: 12))

        app.buttons["back"].tap()
        let keep = app.buttons["pauseReceiptImport"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        keep.tap()

        let resume = app.buttons["resumePendingImport"]
        XCTAssertTrue(resume.waitForExistence(timeout: 12))
        XCTAssertFalse(photo.exists)
        XCTAssertFalse(app.buttons["receipt-0"].exists)

        app.terminate()
        app.launchArguments = ["--t05-synthetic-preview", "resume"]
        app.launch()
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        resume.tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["readLocal"].exists)
        XCTAssertTrue(app.buttons["cameraRetake"].exists)
    }

    func testDeniedRestrictedAndSimulatorFallback() {
        for fixture in ["denied", "restricted", "unavailable"] {
            let app = launch(fixture)
            XCTAssertEqual(app.buttons["cameraSettings"].exists, fixture == "denied")
            XCTAssertFalse(app.buttons["cameraShutter"].exists)
            capture("camera-" + fixture, app: app)
            XCTAssertTrue(app.buttons["Photo library"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["Files"].exists)
            app.terminate()
        }
        // Real Simulator hardware discovery, without any fixture override or permission request.
        let app = launch()
        XCTAssertTrue(app.staticTexts["No camera available"].waitForExistence(timeout: 10))
        app.buttons["cameraCancel"].tap()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10))
    }
    func testLandscapeCaptureAndStandardActionHeights() {
        let app = launch("live")
        XCUIDevice.shared.orientation = .landscapeLeft
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.frame.width > app.frame.height }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
        // Wait through UIKit’s rotation animation before taking the visual evidence.
        Thread.sleep(forTimeInterval: 1)
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["cameraShutter"].isHittable)
        XCTAssertTrue(app.buttons["cameraCancel"].isHittable)
        capture("camera-landscape", app: app)
        app.buttons["cameraShutter"].tap()
        XCTAssertTrue(app.buttons["readLocal"].waitForExistence(timeout: 10))
        let next = app.buttons["readLocal"]
        XCTAssertTrue(next.isHittable)
        XCTAssertLessThan(next.frame.maxY, app.frame.maxY - 8)
        let crop = app.buttons["cropImportPhoto"]
        XCTAssertTrue(crop.isHittable)
        let image = app.images["uploadImage"]
        XCTAssertTrue(image.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(image.frame.height, 140)
        XCTAssertGreaterThan(crop.frame.minX, image.frame.maxX)
        capture("camera-landscape-photo-check", app: app)
        crop.tap()
        let handle = app.descendants(matching: .any)["importHandle-0-4"]
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        XCTAssertTrue(handle.isHittable)
        let apply = app.buttons["applyImportCrop"]
        XCTAssertTrue(apply.isHittable)
        XCTAssertLessThan(apply.frame.maxY, app.frame.maxY - 8)
        capture("camera-landscape-crop", app: app)
        app.buttons["back"].tap()
        XCTAssertTrue(app.staticTexts["Check photo"].waitForExistence(timeout: 5))
        app.buttons["back"].tap(); app.buttons["Discard changes"].tap()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["receipt-0"].exists)
    }
    func testCaptureFailureRetryAndLargeText() {
        let app = launch("failure", extra: ["--t05-large-text", "--t05-opaque", "--t05-reduce-motion", "--t05-contrast"])
        XCTAssertTrue(app.buttons["cameraShutter"].isHittable)
        capture("camera-large-text", app: app)
        XCTAssertGreaterThan(app.staticTexts["Keep all four edges in view"].frame.height, 50, "Camera guidance must honor the large-text test environment")
        app.buttons["cameraShutter"].tap()
        XCTAssertTrue(app.buttons["cameraRetry"].waitForExistence(timeout: 10)); app.buttons["cameraRetry"].tap()
        XCTAssertTrue(app.buttons["cameraShutter"].waitForExistence(timeout: 10)); app.buttons["cameraCancel"].tap()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10))
    }
}
