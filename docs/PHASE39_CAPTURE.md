# Phase 39 · Faster capture and review

## P39-01 · Cost audit

The [P38-11 baseline](P38_11_ACCEPTANCE.md) measures four taps from the wallet to a draft (+, shutter, Read on device, Save draft). Quick capture takes three to keep a pending photo, then another to review it. Neither path should silently save a final receipt. The old queue required leaving and reopening the camera between receipts. Waiting photos already had Review next receipt. Saved drafts did not. The focused editor already had a zoomable original, but fields can scroll it away when the keyboard appears.

## P39-02 to P39-04 · System entry

Add **Sliplet → Scan receipt** through Lock Screen customization or the Control Center gallery. For the Action button choose the control or the Scan receipt shortcut. The English Siri phrases include “Scan a receipt with Sliplet” and “Take a receipt photo with Sliplet”. Both extension and app include the same OpenIntent. The [system control](https://developer.apple.com/documentation/widgetkit/creating-controls-to-perform-actions-across-the-system) has no access to the receipt store or camera.

Device authentication and Sliplet's own lock still apply. The action opens the existing camera from an available wallet. It never triggers the shutter. A pending request is in memory only, coalesces repeat requests and expires after 30 seconds. A busy editor, search, competing notification or presented sheet takes precedence. Return to the wallet and invoke again in that case. A pending import switches new shots to the waiting queue. No custom URL scheme or automatic upload.

## P39-05 · Keep camera open

After enabling Quick capture, tap the stack in the upper right. The stack is also available when adding to an existing queue. Each extra receipt takes one shutter press. The first quick capture uses the existing encrypted checkpoint and on-device read. Subsequent photos enter the protected inbox for explicit review without waiting for OCR. Each write gates the next shutter. The count only advances on success. Exact duplicates skipped by the queue do not increment it. Finish with the checkmark. Single-shot, retake, Photos and Files keep their existing routes.

## P39-06 · Corrections

While typing, the keyboard bar shows the linked portion of the original. Tap to enlarge. It reuses the oriented display raster and existing evidence geometry. Missing boxes leave the bar clear. This adds no OCR and never changes a value, marks a receipt checked or bypasses Apply.

## P39-07 · Saved drafts

Open a saved draft from To review. After saving, Next draft visits the remaining drafts in the initial order once. Saved drafts remain drafts until explicitly completed. Removed, archived or completed records are filtered out. Returning to the wallet ends the sequence. New imports retain the separate waiting-photo action.

## P39-08 · Verification

- 73 simulator tests passed in ReceiptAppLockTests, ReceiptCorrectionTests, ReceiptPhase3Tests, ReceiptStorageTests and ReceiptWorkflowTests. Covered request expiry, lock recovery, original preservation, queue protection, three draft saves without cycling, geometry and cancellation.
- 13 distinct T05Workflow UI tests passed across 15 executions on standard and SE simulators. Coverage included a failed authentication and retry before camera access, two different photos in one session, exact duplicate skipping, queue capacity, existing unfinished work, backgrounding, large text, landscape and the linked image strip during correction.
- The ordinary first draft remained four taps. The + button stayed 64 pt wide with zero center displacement. In the simulated series run the first and second keep confirmations appeared at automation timestamps 10.79 and 12.65 s, with a single additional shutter tap. This includes polling overhead and is not physical capture latency.
- The unsigned iPhone Release build includes SlipletCapture and the existing share extension. Inspected the WidgetKit point, launch and authentication metadata in both intent targets and the two compiled Siri phrases in the app. Tests invoke the intent in process. Xcode failed to collect simulator diagnostics after the successful unit suite (simctl lookup). Some existing store tests logged SQLite teardown warnings.
- Device check still needed. Add the control to Lock Screen and Control Center, configure the Action button and try Siri from a cold and warm launch. Verify device authentication, permission denial, rotation, rapid shooting and interruption with a real camera. No signing, installation, personal images or live AI services used for this acceptance.
