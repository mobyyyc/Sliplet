# Phase 20 · Continue interrupted edits to saved receipts

Phase 19 added shortcuts for incomplete saved receipts and interrupted photo imports. Editing a completed receipt starts a separate working copy. The next goal is to let someone resume that copy after leaving Sliplet.

| Task | Scope |
| --- | --- |
| P20-01 · Audit interruptions | Edit two fields in a fictional completed receipt. Compare the state after switching apps, returning behind an immediate app lock, and relaunching the process. |
| P20-02 · Recover the working copy | Offer **Continue editing** in the affected receipt's detail view after an interruption. Restore the working copy from local encrypted storage. |
| P20-03 · Verify and close | Exercise recovery, explicit discard, save, conflicts and an existing finalized split. Verify foreground return and real app-lock behavior on the iPhone 15 Pro after separate installation approval. |

## P20-01 · Simulator results

An isolated iPhone 15 Pro Simulator running iOS 27.0 tested app logic from `51b940c` with a fictional, reviewed 31-item receipt. Each run edited the merchant and first item description, verified both edits in the form, and interrupted the session without saving. After returning to Wallet, the test searched for the same receipt, reopened it, and compared the saved merchant, item description and line identifier. The original image reopened in all three scenarios.

| Interruption | Observed on return |
| --- | --- |
| Switch apps with app lock off | Wallet returned with three saved receipts. Both unsaved changes were gone. |
| Switch apps with immediate app lock | The lock screen hid the editor and Wallet controls until a successful simulated unlock. Both unsaved changes were gone. |
| Terminate and relaunch | The fictional store reopened without reseeding. Both unsaved changes were gone. |

The existing explicit-discard test also passed. The first automation run used fixed taps on the overlapping Wallet stack and could not reliably reopen the target. The completed run used Search to select the receipt. The run used a test-only authentication fixture. Physical Face ID, the hardware lock button and iPhone timing remain outside these findings. The audit changes documentation only.

## Why the edit can disappear

The app flushes the pending photo import when the scene becomes inactive. On backgrounding, the workspace suspends and releases both the saved-receipt edit and its baseline. This happens with app lock enabled or disabled. A saved receipt's current revision and original stay in the receipt store, and opening Edit again loads that revision. A full process exit also clears the in-memory form. [Scene lifecycle](../Sliplet/App/SlipletApp.swift) · [Workspace and editor](../Sliplet/UI/ReceiptWorkspace.swift)

The existing **Save draft** action writes a receipt revision and changes the receipt's review status. Recovery should preserve a working copy independently so an already-reviewed receipt can still be read and used for its existing split while editing is incomplete. [Revision transaction](../Sliplet/Persistence/ReceiptStore.swift)

## Proposed P20-02 behavior

- When a completed receipt has resumable edits, present a single **Continue editing** action in its existing edit button position. The detail keeps displaying the last saved version until the user commits a change. Keep discard in the editor's Back confirmation.
- Associate the encrypted working copy with the receipt ID and the revision it was based on. Persist meaningful form changes during editing, with a bounded write cadence, and handle interruptions using the existing privacy lifecycle. Define the protection window for a sudden termination based on the last successful checkpoint. Keep working copies on this installation for the first version.
- Restore the changed fields and, when its row still exists, the editing position. Keep the original image and field provenance available, retain the review rules, and require the existing reconciliation and save checks. Reopening the original from the editor should preserve the working copy.
- If the receipt's revision changes, reject applying the stale copy and surface a clear recovery choice. Explicit discard removes the working copy. A successful save removes it in the same transaction as the receipt revision. Deletion removes the associated copy as well.
- Verify no extra receipt or card appears in Wallet, no saved totals or split are changed by checkpoint or discard, and an intentional save follows the existing split reconciliation rules. Cover a pending photo import and a saved incomplete receipt alongside an interrupted edit.
