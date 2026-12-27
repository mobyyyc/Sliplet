# P38-01 · First use, unfinished work and retrieval

Scope — iOS Simulator, fictional records and simulated shutter only. No change to the app, default reader, checkpoint semantics, upload approval, reconciliation or camera. The observations below describe the UI, not user behavior. No person was timed or asked to explain the states. Do not infer retention, comprehension or device latency.

## Product decisions for the next tasks

1. **Make a saved draft distinguishable from an import.** The empty wallet can instruct someone to tap Continue import even when Quick capture has changed the button to Reading on device, Review receipt or Check photo. The pending photo is durable but is not yet a wallet receipt. The queue also says “Saved on this iPhone” while reading. Describe the actual state, e.g. “Photo kept · Review to save”. A draft is already in the wallet. Use “Saved draft · Continue editing”. Avoid labeling either as finished.
2. **Keep the inbox independent of search.** ReceiptWorkspace.savedDraftShortcutCount returns zero whenever hasBrowseFilters is true. This hides all eligible saved drafts from the shortcut and inbox while paused imports and waiting files still count. Keep nonarchived drafts available with stable identity and make scope explicit. Do not weaken archive exclusions or discard confirmations.
3. **Keep capture predictable.** ReceiptHome.walletImportActions places the review action and options before + in the same horizontal stack. Its specified diameter changes from 64 to 48 points when work appears. Preserve an accessible, stable capture target while changes in count or title occur. Retain the direct single-item path.
4. **Clarify what tapping a waiting photo will do.** ReceiptSharedInboxView already separates In progress, waiting receipts and Saved drafts. Reuse this list. The same chevron starts review when the import slot is free but opens a preview when busy. Label the latter “Preview” and explain how to continue the current item. Keep the queue and original intact.
5. **Make the original faster to present.** A matching item currently takes two taps to show its original. The tested return preserved the query and row. Keep row navigation and offer a direct original action in P38-04. Avoid adding a new screen.

## Repeatable paths

Count deliberate taps, excluding typing, permission prompts, waits, checks and optional detours. Counts describe the tested paths and are not efficiency targets for all receipts.

| Starting point | Path | Outcome |
| --- | --- | --- |
| Empty wallet, normal capture | + → shutter → Read on device → Save draft | 4 taps to draft detail. Returning to the wallet takes one more. |
| Empty wallet, Quick capture | + → Quick capture → shutter | 3 taps to a pending local read. A fourth opens review once ready. Saving is still separate. |
| Paused import | + → shutter | 2 taps to the queue. Resume returns to the original pending item. |
| Search match | Match → Original | 2 taps. Done → Back returns to the result. |

## Simulator evidence

11 distinct UI tests passed in T05Workflow. Use the dedicated Phase 37 simulator with the three fictional 2036 Photos fixtures for library and mixed queue checks. The mixed screenshot showed “1 saved” in the pocket and “To review 3” underneath. The draft belongs to both counts. These represent one saved draft, one pending import and one waiting image, not four separate receipts.

- ReceiptCameraUITests — testFirstDraftAndSecondCaptureBaseline, testCaptureWithUnfinishedImportQueuesWithoutReplacement, testQuickCaptureReturnsToWalletAndOpensLocalReview, testRetakeUsePhotoOriginalAndSaveDraft, testSingleLibraryPhotoStillAsksForReaderInQuickMode, testCancelDiscardsPhotoAndBackgroundPreservesUnfinishedImport.
- ReceiptUploadUITests — testWalletKeepsCurrentImportWaitingPhotosAndSavedDraftsDistinct and testPreviewRedactionConsentAndFictionalSend. Editing redactions clears approval. No live upload.
- ReceiptSampleUITests.testFirstLaunchCanReadAndSaveTheBundledSample, ReceiptPDFImportUITests.testTextReceiptSelectedFromFiles and ReceiptBrowsingUITests.testClearPurchaseFiltersKeepsSearchScopeAndOriginalReturn.

The new camera test recorded a + center shift of 85 pt to the right after the first draft, width 64 → 48 pt. The first test attempt expected Check photo directly on a second shutter tap. The simulator uses identical bytes twice, so the corrected test verifies both duplicate choices, explicitly imports another copy, then pauses it. The original draft and interrupted copy appear separately. This is not the normal path for a distinct second photo.

Reference only, one run on the dedicated simulator. XCTest tap to next element existence took 2.16 s for camera entry, 1.83 s for photo check, 2.37 s for local read to review and 1.49 s for draft to detail. These include UI automation idle waits and polling. Do not treat them as app latency or human task times. One five-test batch reported a post-run simctl diagnostics collection warning. Test results and screenshot attachments were available.

## Human follow-up

Without naming controls, ask a new user to keep one receipt, pause a second, explain which is already in the wallet, then show the first original to a cashier. Record first wrong tap, recovery, assistance, actual elapsed time and their exact answer. Compare against the same tasks after P38-02–04. Test physical capture and permissions separately when authorized.
