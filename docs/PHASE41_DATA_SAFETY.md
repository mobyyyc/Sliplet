# Phase 41 · Data safety and sync

P41-01 through P41-07 complete for local and simulator scope. Live sync remains blocked. Prioritize this phase before Phase 38. Keep existing numbers. Start with recoverability, then opt-in sync for one person's devices. A user must be able to stay offline, lose a phone, or undo a mistaken deletion without relying on the current state of another device.

## Starting point

ReceiptStore excludes its directory from system backup. StoreKey uses a non-synchronizing device-only Keychain item. App lock gates access. ReceiptBackup and ReceiptBackupView already support password-encrypted export, preview and additive restore across local keys. ReceiptBackupTests cover large archives, tampering, changed previews, rollback and divergent local edits. Reuse these paths. Existing local-wins restore is unsuitable for resolving concurrent edits automatically.

## Settings → Data & Sync

Show Storage with local usage, Recently Deleted with its count, Backup and Sync. Backup shows the last confirmed export date, subsequent changes and a Verify backup action. Distinguish no recorded export, exported, and verified on a specific date. A historical event cannot prove a file still exists. Sync starts Off. When enabled show pending changes, last completed exchange, paused reason or conflicts and one recovery action. Keep the wallet free of routine status banners.

## Delivery order and acceptance

### P41-01 · Recovery audit and restore drill

Create a coverage matrix from store, export and restore code. Classify originals, revisions, drafts, splits, refunds, wallet rules, shopping, return dates, reminders, paused imports, inbox and preferences separately. Explicitly exclude credentials, app lock secrets and developer exports. Use fictional data on two isolated stores with different keys. Compare IDs, original digests, history and relationships after restore. Re-run against an occupied store and an older backup. Report missing classes, duplicates, skipped edits and exact counts. Wrong password, corruption, cancellation or insufficient space must leave existing data intact. No production schema change in this task.

### P41-02 · Backup status and verification

Fix confirmed coverage gaps or show exclusions before export. Persist only a successful Files handoff and the snapshot revision it represents. Never advance on generation, cancellation or failure. Reopen a user-selected archive with its password, validate the complete contents without committing, and distinguish an older file from the latest snapshot. No saved password. Exercise relaunch, intervening edits, large files and background cleanup.

#### Delivered in Settings → Encrypted backups

- Last export and verification dates belong to this installation. Files must report a successful save. The app retains no password, external path or permission to monitor the file. Prior exports remain usable but have no recorded date until a new save.
- The encrypted local history stores a fingerprint of the randomized archive header and an export-time revision of the saved records, shopping list, wallet settings, collections and return metadata. Original assets are immutable. Change detection reads the identifiers and short encrypted row prefixes within the export transaction. It conservatively flags a rewrite even when the resulting values are identical. It does not re-read originals or claim the file is still available.
- Verify backup runs the full reader and isolated staging checks, including original digests and the end of the stream. No restore preview or merge is enabled. Only the matching export receives a verification timestamp. A different valid file displays its own creation date and count. Relative age uses the archive creation clock.
- Export warns about local pending work and interrupted edits. Saved drafts are included. Destination settings remain local and return notifications stay off. No archive format change. See [coverage](P41_01_RECOVERY.md).

### P41-03 · Recover accidental deletions

Ordinary deletion moves a receipt to Settings → Recently Deleted for 30 × 24 hours. The list shows the merchant, date, amount and exact expiry. Restore rejects expired records even if the list was left open. Cleanup runs when the protected store is activated and on entry to Recently Deleted. Early permanent deletion requires separate confirmation. Whole-library purge clears the bin. Previously deleted receipts cannot be recovered by this change.

The original and history remain encrypted in place. An encrypted metadata entry preserves the deletion token, deadline, return state and explicit wallet assignments. A connection-local SQLite view omits these records from the active wallet, search, totals, evaluation and new manual backups. No file conversion or schema rewrite is required. Older builds do not know the filter and must not be used to manage this store while it contains deleted receipts.

Restoration verifies the original and reconnects existing wallets by ID, including rule exceptions. It preserves split and refund evidence. Return dates come back with notifications off. Old backups skip IDs still in the bin. Independent copies in Photos, Files or prior exports are unchanged. Permanent deletion removes the local record and cascading original, not external copies or independently saved shopping entries. SQLite may reuse freed pages.

### P41-03A · Storage usage and management

Settings → Privacy & data → Storage displays measured local data, available device capacity, a segmented bar with labeled values, refresh time and estimated reclaimable bytes. The total covers allocated database, published inbox files and tracked temporary files. Database shares estimate encrypted payloads by length without decoding originals. The residual includes indexes, metadata and pages SQLite may reuse. External copies, application binaries, system caches and cloud storage are outside this scope.

Largest Receipts sorts originals by file size and opens the selected receipt. Select multiple, review the count and confirm moving to Recently Deleted. The whole move rolls back on a stale record. The same 30-day recovery and separate permanent deletion rules apply. A move does not imply freed space.

Clear Temporary Files appears only for eligible data. Only previous-session backup and reimbursement staging folders with the expected two UUIDs, untouched for 24 hours, qualify. Skip links, unknown and current-session paths. Recheck the identity, size and modification time immediately before removal. Report skipped folders and remeasure rather than reporting predicted savings. Do not clear waiting imports or exported copies. Unmarked legacy directories are outside this manual cleanup.

### P41-04 · Private sync feasibility and recovery decision

[Decision and remaining gates](P41_04_PRIVATE_SYNC.md) · Local prototype only. Keep real sync disabled.

Evaluate a private CloudKit database with [CKSyncEngine](https://developer.apple.com/documentation/cloudkit/cksyncengine). Use a local fake transport first. Keep the database key device-only. Document payload and metadata exposure, independent recovery or device enrollment, key loss, revocation and account switching. Require a reviewed recovery design and a new-device decryption drill before enabling real writes. No credentials, raw database files, notifications, temporary imports or diagnostic exports in sync. Keep manual backup independent. If provisioning or recovery is unresolved, keep sync disabled and report the gap.

### P41-05 · Incremental sync with offline replay

Completed offline only. Explicit enrollment in disposable debug stores creates SQLite triggers and seeds existing active receipts in one transaction. Pending IDs coalesce edits into complete revision histories. A receipt stays pending until its current revision is acknowledged. Imports advance the cursor in the same transaction as the data. A store binds to one account, library and generation and rejects a different scope. P41-06 isolates divergent histories for review.

OfflineReplicaTests models a remote zone with encrypted events keyed by receipt and revision, plus encrypted assets reused by stable asset ID across revisions. The fake checks staged bytes before publishing. It retains the server in memory across client reopen. This tests neither bounded-memory streaming nor actual OS termination. Disk and quota limits are injected. Real sync and account migration remain disabled. Do not use this prototype with user stores.

Original criteria — Start with saved receipts, revisions and originals. Record changes transactionally, use stable IDs and deduplicate assets. Stage large originals, check integrity and publish only complete records. Persist engine state per account. Retry interrupted uploads without duplicates. Test two stores editing offline, process termination, low storage, quota, duplicate events and interrupted initial merge. Local edits remain usable. Never imply instant delivery.

### P41-06 · Conflicts, deletion and linked data

Offline prototype complete in disposable DEBUG stores only. Concurrent revisions go to an encrypted review queue keyed by receipt and event. Other receipts can advance. A scope mismatch on enrollment pauses the replica across restart. Only explicit resumption of the original scope succeeds. Local edits remain available.

Recently Deleted stays local during the undo period. Permanent deletion or expiry records an authenticated marker with the asset ID and revision ancestry. Reconcile all markers before replay. Covered copies move out of active receipts. Newer or divergent edits remain for review and cannot publish over a marker. Retired IDs cannot re-enter via trash restore or archive merge. Recovery in an independent store remains available. The fake retains historical events and assets. This tests suppression of stale records, not cloud erasure.

A separate encrypted linked snapshot requires matching active receipt IDs, asset digests and revisions. Validate wallet overrides, shopping lines, split assignments, refund evidence and deadlines transactionally. Retain unchanged local notification preferences. Reject mismatched generations or changed local state. The encrypted checkpoint now persists the agreed base and sequence per enrolled store. Production requires conflict review UI, explicit resolution, retention and purge rules for review copies and assets, and real account lifecycle checks. Do not enable live sync.

Original criteria — Before exposing sync, handle concurrent edits, edit versus deletion, late offline devices and stale restores. Keep both conflicting versions available for review. Never resolve amounts by timestamp alone. Use deletion markers and a safe rejoin strategy to prevent resurrection. Include dependent wallets, shopping, refunds, splits and returns only after relationship checks pass. Keep reminder scheduling local. Disabling sync keeps local data. Changing accounts pauses transfers and requires explicit scope selection.

### P41-07 · Acceptance and rollout

**Decision** — Keep manual backups independent and leave cloud sync off. No live provisioning, user data, physical iPhone or CloudKit writes were involved.

- iOS 27 iPhone 15 Pro Simulator ran 104 selected XCTest cases across OfflineReplicaTests, PrivateSyncRecoveryTests, ReceiptBackupTests, ReceiptAppLockTests, ReceiptStorageTests, PersistenceTests and SplitPersistenceTests. 103 passed. Hardware file protection was skipped. A newly created simulator passed 3 UI cases using fictional launch fixtures for authentication failure and retry, archive verification without restore, and storage navigation.
- Two independent keys and stores reconciled 256 synthetic PNG originals (273,173,504 bytes with ancillary padding), reopening the receiver halfway through initial replay. Each side edited 16 distinct receipts offline. Replaying 288 events left exactly 256 receipts per side, 256 asset uploads, matching histories, all 512 original digest checks, identical wallet references for 64 members and empty outbound queues. No duplicate or missing records observed.
- Final single Debug run in seconds, including simulator I/O — seed 1.15, initial exchange 3.35, edits and exchange 0.42, linked transfer and verification 0.75. Process high-water RSS 409,550,848 bytes. Moving fake server assets from memory to encrypted temporary files reduced peak RSS from 682,459,136 to 408,387,584 bytes in the initial matched workload. Final PNG fixtures replaced trailing padding to avoid decoder warnings. These are test host measurements including the fake server, not phone performance or network predictions.
- A second zone could neither publish nor fetch another scope. Returning to the original scope required explicit resumption after mismatch. A peer deletion survived replay and the original archive restored only to an independent clean library. Log searches found no fixture merchant, wallet, test password or selected raw payload markers in the captured UI and regression logs. This is a limited check.
- Before rollout, complete the P41-04 and P41-06 gates, test actual device lock during transfers, interruption, account change and fresh enrollment on separate physical devices, profile memory with realistic images, and repeat log review with an approved development container. Stop on loss, duplicates or disclosure. Pause transfers and retain local data on rollback. Simulator approval does not enable release.

Original criteria — Test fresh install, restore from independent archive after synced deletion, two-way reconciliation, lock, account changes, offline use and large libraries. Compare record counts, asset digests and references, measure time and peak memory, and inspect logs for sensitive data. Require zero silent loss, duplicate imports or cross-account disclosure. Record simulator and live evidence separately. Simulator first. Real account, device and physical protection checks remain deferred until requested. Do not ship sync on simulated results alone.

## Follow-up after Phase 40

- Offline linked data now includes notes, tags, archive and star flags, item return status, warranty and return dates, and verified refund references. Notification identifiers and schedules stay local. Unchanged deadlines retain local choices. Stale refund relationships reject the snapshot.
- The store commits the last agreed snapshot and sequence with its linked changes. Reopening preserves that baseline. Older and conflicting same-sequence payloads fail. Identical replay leaves new local edits intact. A permanent peer deletion against an unshared note goes to review. Checkpoint state stays outside manual backups.
- 111 selected tests ran on Simulator, 110 passed and the hardware-only file protection test skipped. The 256-receipt fictional workload used 273,173,504 bytes of originals. Initial exchange took 3.39 seconds and test process peak RSS was 407,502,848 bytes. These numbers include the local fake transport.
- Refund unlink and permanent erasure now clear the matching item reference in the same local transaction. A reversible move to Recently Deleted retains it. A regression reproduced a rejected linked snapshot after permanent refund deletion, then verified subsequent note and return updates on an existing peer and a fresh peer. No refund amounts are recalculated.
- [Development provisioning and offline recovery drill](P41_04_PRIVATE_SYNC.md#development-signing-follow-up). Xcode rejected the Personal Team. No live container or online functionality is verified.

## Boundaries

No shared family wallets, third-party backend, automatic cloud uploads, OCR changes or replacement of the current backup format in the initial scope. The first useful release is verified manual recovery, independent of sync readiness.
