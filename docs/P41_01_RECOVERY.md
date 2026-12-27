# P41-01 · Recovery audit

Scope: password-encrypted manual backups. Isolated iOS Simulator stores with fictional images and different temporary keys. No production database, device, account, network sync or schema changes. Restore adds missing records. It cannot reconstruct the entire previous installation.

## Coverage matrix

| Class | Export and recovery | Evidence |
|---|---|---|
| Saved receipts, including saved drafts | Original asset bytes, receipt and asset IDs, extraction, revision history, review state and guidance preserved. Existing IDs keep local data even if the backup is newer. | Mixed recovery, cross-key round trip, divergent edits |
| Organization, splits and refunds | Star/archive flags, split plans and refund links travel with the record. Verify totals and source links after restore. | Cross-key split, refund and unlink tests |
| Custom wallets | Includes rules and manual assignments. Matching ID or normalized name skips the wallet. Overrides for conflicting originals are omitted. | Wallet rules and exceptions test, backupMergePlan |
| Shopping | Missing items added, existing edits kept. Older archives without shopping leave it untouched. | Shopping cross-key and legacy tests |
| Returns | Return dates and handled status for newly added receipts. Local decisions survive. New tokens, no scheduled notifications. | Return backup test |
| Wallet appearance and gestures | Present in manifest and staging. Destination preferences retained even on a fresh store. | Cross-key round trip, mergeBackup |
| Unfinished camera/import | Local checkpoint and pending photo excluded. Saving a draft changes coverage. | Pending capture drill, writePendingImport |
| Waiting shared inbox | Separate store outside the export stream. Waiting photos are not saved receipts. | Code inspection of SharedReceiptInbox and exportBackup |
| Credentials, local key, app lock and provider settings | Not part of the export stream. Configure separately. | Manifest and writer inspection |
| Developer evaluation archive | Separate output for analysis, not a restorable backup. | Evaluation export test, ReceiptBackupView |

## Reproducible drill

Run the Sliplet scheme in Debug with the iOS Simulator destination and only SlipletTests/ReceiptBackupTests. Inspect the following aggregate assertions in SlipletTests/ReceiptBackupTests.swift.

- testMixedRecoveryAcrossKeysAndReplayOfOlderBackup closes the source before opening the archives. The v4 archive adds 2 receipts (one revised draft, one finalized split), 1 custom wallet, 1 shopping item and 1 return date. Replaying it skips 2 receipts, reports 0 conflicts and adds nothing. A prior v1 snapshot skips 1 receipt with 1 conflict. Final count 2, both records and both original digests match, all three related collections preserved. No duplicate or overwritten receipt.
- testOccupiedStoreSurvivesNoSpaceAndCancellationBeforeCommit injects ENOSPC or revokes the permit after writes and before commit. Reopening after each attempt shows 1 unchanged local receipt and original, 0 incoming receipts, 0 wallet additions and 0 shopping additions. This tests transaction rollback, not a physically full filesystem.
- testPendingCapturesRemainLocalAndRejectedArchivesDoNotChangeDestination checks a separate pending capture is excluded while a saved draft migrates. Wrong password and truncation fail during staging. Both destination records and the destination checkpoint remain.
- The existing large archive test exceeds 256 MiB and checks 16 originals. Existing tests also cover tampering, invalid counts, stale previews, rollback, duplicate ownership and suspension.

## P41-02 actions

Before export, surface unfinished intake and waiting photos separately and offer review or save as draft. Never silently mark them backed up. Explain that preferences stay local and notifications need re-enabling. Treat a successful export as a historical event. Verify the selected archive independently without merging. Keep “different versions skipped” explicit. A valid older archive can be missing newer purchases. No claim about physical file protection, cloud persistence or available space on a real device.
