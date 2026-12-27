# Phase 38 · Everyday receipts and product history

P38-01 through P38-04 complete on simulator. Remaining work is planned. Preserve the current import workflow. This supersedes the earlier save-before-review proposal and the Smart Shopping expansion. Keep the paper wallet and annual archive. No new home tab, tutorial carousel, points or automatic reminders. The two goals are to make everyday actions easier to understand and to connect the same product across receipts when the user asks.

Treat different phones as a separate continuity requirement. The product history must already work on a single phone. Test cross-device behavior with fictional offline replicas before any live rollout.

## P38-01 · Baseline and import regression checks

[Baseline observations and regression results](P38_01_BASELINE.md). Human comprehension remains unmeasured.

Observe first use, retrieval and a second capture with work pending. Use fictional receipts, record taps, wrong turns, delays and whether testers know what has been saved. Cover the current Check photo, reader choice, per-image upload consent, review, draft, Finish, Quick capture, Photos, Files, cancellation and interruption paths. No new auto-save, mandatory onboarding or change to capture defaults.

## P38-02 · One place for unfinished work

Implemented with a fixed 64 pt camera button and a filter-independent inbox. Large text can use a tray symbol with the count.

Keep a single stable To review entry with a count when needed. Separate waiting imports, interrupted work and saved drafts using short status text and a clear next action. One tap resumes a single item. Multiple items open a compact list. Preserve the current recovery, discard confirmation and original retention rules. Never count one item twice or describe an import checkpoint as saved. Keep the camera accessible.

## P38-03 · First use and save feedback

The empty wallet explains the camera, Photos and Files in one line of guidance. A committed revision briefly changes the detail title to Draft saved or Receipt saved. The existing paper lift eases into place after import. Physical feedback still needs device verification.

Use one contextual hint in the empty wallet. Improve the existing confirmed save transition with a subtle paper movement and one haptic. Distinguish saved draft, finished and queued states. Never signal success before persistence. Keep secondary tools in context. Check interruption, reduced motion and large text. No extra step in the import flow.

## P38-04 · Find and show the original

Implemented with a separate original button outside selection mode. Capture date (undated) uses the original extraction timestamp only for missing purchase dates. This temporary range cannot become a purchase-date wallet rule.

Preserve existing search, match context, wallet scope, filters and return position. Make the original accessible in one tap from a result. Offer capture-date browsing when purchase date is missing, explicitly labeled. Keep sharing and return reminders optional. No guessed dates.

## P38-05 · Diagnose missing History entries

Build a fictional regression set for abbreviations, multilingual names, OCR differences, different stores, store-specific codes, variants, weighted goods, multipacks and duplicate scans. Measure current suggestions separately from confirmed links. Existing PurchaseLinkEngine requires distinct receipts and images and positive amounts. Discovery uses the same normalized merchant and matching codes if both present, otherwise exact normalized descriptions. Respect prior different-product decisions and current evidence checks. Preserve a manual link path for misses.

## P38-06 · Manual AI organization

Add Organize purchases to Purchase Overview, with a secondary shortcut from sparse History to the same flow. Never start from import or in the background without a user request. Default to all saved, non-trashed receipts across wallets, deduplicated by receipt ID. Offer current wallet as an explicit alternative. Choose last 7 days, past calendar month or past 6 months as rolling ranges ending today in local time. Display exact dates, receipt and eligible line counts, exclusions and destination before running. Report undated receipts separately with an explicit include option. Flag incomplete drafts, missing evidence, refunds and duplicate scans separately rather than silently treating them as purchases.

## P38-07 · Candidate matching and privacy

Start from saved item rows. No repeated whole-image OCR. Normalize names, units and codes locally and shortlist similar rows, including cross-store possibilities. Evaluate the on-device model against this baseline before committing to a provider. A separate optional cloud batch requires explicit disclosure and confirmation of provider, fields, scope and possible charges. Send only necessary item text, product codes, package hints, scoped store aliases and opaque row references. No images, account data, receipt totals or full receipts. No automatic cloud fallback. Validate model-returned references against the snapshot. The model cannot rewrite amounts or create purchases. Chunk by candidate group, show progress, support cancellation and safe restart, invalidate changed evidence, reuse unchanged work.

## P38-08 · Review groups and undo

Show a compact summary of receipts scanned, suggested groups, unclassified rows and exclusions. One card per proposed product with original names, store, dates, amounts, pack details and reasons. Allow removing a row, separating variants, confirming a group, skipping or marking different. Allow a single Apply action for explicitly selected groups. No silent approvals. Keep existing manual exclusions authoritative. A model suggestion never establishes price comparability. Use explicit group membership with stable IDs and source evidence. Do not infer A=C solely from A=B and B=C or generate quadratic mirrored pairs. Check for contradictory manual decisions, stale revisions and deletion at commit. Apply transactionally and support undo without overwriting later edits.

## P38-09 · History and compact summaries

After confirmation, every member opens the same History, preserving the original printed name, date, price and link to its receipt. Show purchase occasions, last purchase and recent comparable prices from stored evidence. Count distinct receipts, separate currencies, unknown quantities and incompatible packs. Use existing price rules. An unapproved suggestion cannot enter a confirmed summary. Show a useful no-match state and manual correction. No new dashboard or shopping feed.

## P38-10 · Backup and cross-device continuity

Version group membership, explicit exclusions and undo provenance. Test encrypted export and independent restore, older archives without groups, partial restores, deleted receipts and changed lines. Keep missing references unresolved. Phase 41 does not currently transport purchase decisions. Extend its offline replica simulation to cover both existing mirrored links and new groups, with explicit account scope, membership validation, concurrent merge versus split, deletion markers and idempotent replay. Do not transfer credentials, original AI prompts or raw responses. Real iCloud remains blocked by Phase 41 gates. No live phone-to-phone promise.

## P38-11 · Acceptance and repeat use

Compare with P38-01 using five first-time volunteers when available. Proposed targets are four unaided successes in five for save and retrieval, no additional import steps, one tap from result to original and zero false saved confirmations. Measure second-day saves and successful later retrieval over 14 days with opt-in feedback, accounting for opportunities. No tracking SDK. Test VoiceOver, larger text, small screens, reduced motion and interrupted animations. Report suggestion precision, missed matches, false merges, processing time, memory and cancellation for each range. Require zero overwritten original fields, unintended merges, duplicate entries or lost exclusions. Keep real-world accuracy and retention unclaimed until measured.
