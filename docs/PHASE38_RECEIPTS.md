# Phase 38 · Everyday receipts and product history

P38-01 through P38-11 complete on simulator. Device and volunteer checks remain open. Preserve the current import workflow. This supersedes the earlier save-before-review proposal and the Smart Shopping expansion. Keep the paper wallet and annual archive. No new home tab, tutorial carousel, points or automatic reminders. The two goals are to make everyday actions easier to understand and to connect the same product across receipts when the user asks.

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

Simulator baseline complete. Reproduce with `PurchaseLinkTests.testHistoryDiscoveryBaseline`. Each fictional pair uses two saved receipts and checks the targeted line in both directions. Package changes count as distinct in this fixture. The cases deliberately stress known boundaries and cannot estimate production accuracy.

| Before user decisions | Shown in History | Missing from History |
| --- | ---: | ---: |
| Same product | 4 | 8 |
| Different product or pack | 1 | 4 |

- The four hits cover whitespace and case, compatible full-width text, a missing code with an exact name and a stable code despite abbreviation.
- Eight misses cover abbreviation without codes, translation, OCR substitution, cross-store name, cross-store local codes, a changed code, variable weight in the description and equivalent multipack notation.
- A reused store code surfaced a different size. Variant, different pack count, conflicting codes and unrelated cross-store codes stayed apart. History currently presents suggestions and confirmed links together.
- Before review there were zero confirmed pairs. Simulating explicit decisions through the store made all 12 approved pairs visible both ways and suppressed all five rejected pairs. These decisions used known labels and supplied no price evidence. The workspace accepts a cross-store pair even with conflicting codes. History currently offers no general picker for a missed pair. Keep manual selection in P38-09 independent of AI and price comparison.
- Separate guards cover identical image bytes, refunds, one-sided and stale approvals. A revision can make a rejected pair eligible in the raw matcher again. History checks both records for prior exclusions. Apply this check before P38-07 shortlisting and again before P38-08 commits. Current image equality does not detect independent photos of one receipt.
- Compare future shortlists on these same pairs before review. Track recovered misses, false suggestions and user-confirmed coverage separately. Keep the original matcher baseline for comparison.

## P38-06 · Manual AI organization

Implemented as an on-device preview. No model runs, original image reads, uploads or link writes. Open from Purchase overview or History with zero or one other entry. Past month is the default. Calendar windows include today and exclude the corresponding local day one or six months earlier. The weekly option includes today and the preceding six days.

All wallets includes archived records. Current wallet uses its normal membership without temporary filters. Changing scope resets undated inclusion. Only explicitly included undated rows with no other reconciliation issue may enter the preview. Preserve their unconfirmed status in later review. Exclude every copy of repeated image bytes in the selection before classifying refunds and incomplete receipts. Eligible lines require positive amounts and linked original OCR IDs. This cannot detect separate photographs of the same printed receipt.

Add Organize purchases to Purchase Overview, with a secondary shortcut from sparse History to the same flow. Never start from import or in the background without a user request. Default to all saved, non-trashed receipts across wallets, deduplicated by receipt ID. Offer current wallet as an explicit alternative. Choose last 7 days, past calendar month or past 6 months as rolling ranges ending today in local time. Display exact dates, receipt and eligible line counts, exclusions and destination before running. Report undated receipts separately with an explicit include option. Flag incomplete drafts, missing evidence, refunds and duplicate scans separately rather than silently treating them as purchases.

## P38-07 · Candidate matching and privacy

Implemented as a read-only, user-started check. Local matching uses bounded recent examples per key and considers cross-store names. It may miss older candidates. An exclusion on either record blocks a suggestion. Existing approvals require matching evidence and mirrored decisions. No history changes in this step.

| Same 17 fictional pairs | Same products surfaced / 12 | Different products surfaced / 5 |
| --- | ---: | ---: |
| History baseline | 4 | 1 |
| Local shortlist | 11 | 0 |
| Apple model directly comparing all supplied pairs | 8 | 3 |

The rules recovered seven misses, leaving translation unresolved. These are known development fixtures, with no held-out accuracy estimate. The separate Apple probe took 4.13 seconds on simulator across three batches. It was given all pairs, including the negatives, so this does not measure an end-to-end hybrid. Keep local discovery as the default.

Optional checks cover distinct ambiguous inputs in batches of up to six. Reuse completed checks in memory within one unchanged preview and destination. A changed preview or exit starts fresh. Each cloud run or retry needs confirmation. Obvious sensitive patterns are filtered, but free text can still be sensitive. A cancelled request may already have reached the provider. Only fictional request bodies and response validation were tested for cloud providers.

Start from saved item rows. No repeated whole-image OCR. Normalize names, units and codes locally and shortlist similar rows, including cross-store possibilities. Evaluate the on-device model against this baseline before committing to a provider. A separate optional cloud batch requires explicit disclosure and confirmation of provider, fields, scope and possible charges. Send only necessary item text, product codes, package hints, scoped store aliases and opaque row references. No images, account data, receipt totals or full receipts. No automatic cloud fallback. Validate model-returned references against the snapshot. The model cannot rewrite amounts or create purchases. Chunk by candidate group, show progress, support cancellation and safe restart, invalidate changed evidence, reuse unchanged work.

## P38-08 · Review groups and undo

Implemented in Organize purchases → Find matches → Review groups. Each card starts at Skip. Tapping an item changes inclusion and clears its decision. Two or more excluded rows can be moved to a separate card while retaining at least one in the original. Different products applies to a selected pair. Each proposal uses direct anchor comparisons, one row per receipt and disjoint rows within the review. This conservative selection can leave alternate matches out.

Apply stores one group ID and revision-bound membership per participating item inside the encrypted receipt. No inferred pair links or price evidence. A different-products decision uses the existing mirrored exclusion. The store checks current revisions, assets, organization, refund state and saved links, then writes one transaction. Undo restores only link data after conflict checks and lasts until the next Apply, leaving the page or locking. Group-aware History follows in P38-09.

Show a compact summary of receipts scanned, suggested groups, unclassified rows and exclusions. One card per proposed product with original names, store, dates, amounts, pack details and reasons. Allow removing a row, separating variants, confirming a group, skipping or marking different. Allow a single Apply action for explicitly selected groups. No silent approvals. Keep existing manual exclusions authoritative. A model suggestion never establishes price comparability. Use explicit group membership with stable IDs and source evidence. Do not infer A=C solely from A=B and B=C or generate quadratic mirrored pairs. Check for contradictory manual decisions, stale revisions and deletion at commit. Apply transactionally and support undo without overwriting later edits.

## P38-09 · History and compact summaries

Implemented on simulator. History resolves shared group IDs against current revision and asset evidence, plus direct mirrored approvals. A manual pair applies only to those two rows. Existing exclusions take priority. Count unique confirmed receipt IDs including the current purchase, report undated receipts separately, and show up to three recent dated pair comparisons validated by the existing price engine. Suggestions remain visible outside these counts.

Manage matches searches saved item descriptions, codes and merchants without a model. Users can confirm a missed pair, clear an exclusion or mark items different. With explicit confirmation the last action removes the selected item from shared groups and clears that pair’s comparison. Other independent links remain intact.

After confirmation, every member opens the same History, preserving the original printed name, date, price and link to its receipt. Show purchase occasions, last purchase and recent comparable prices from stored evidence. Count distinct receipts, separate currencies, unknown quantities and incompatible packs. Use existing price rules. An unapproved suggestion cannot enter a confirmed summary. Show a useful no-match state and manual correction. No new dashboard or shopping feed.

## P38-10 · Backup and cross-device continuity

Implemented locally and in the DEBUG offline replica simulation. Live iCloud and physical device sync remain blocked by Phase 41 gates.

- New edits write PurchaseLinks v2 inside the existing encrypted receipt. Version 1 remains readable. Removed pair and group IDs are retained per receipt. Undo marks the version reversed without saving an extra copy of the original. The in-session Undo button does not transfer to another device. Older app builds may reject v2 records.
- Encrypted backup preserves the original receipt evidence and confirmed decisions. Additive restore keeps local edits. Missing peers, exclusions and changed revisions do not create confirmed History entries. A backup taken before a deletion still represents its original point in time on an empty, unenrolled device.
- The simulated linked snapshot binds to the enrolled scope and requires matching receipt anchors, mirrored decisions, valid evidence and an agreed base. Conflicts stop the transaction for review. Replaying an identical snapshot is harmless. Receipt retirement and membership removals prevent stale link replay.
- The linked payload contains decisions and references only for matching. No matching prompts, credentials or provider responses are included. The simulated receipt stream also omits stored cloud recognition response bodies while preserving originals locally.
- 70 simulator tests passed using fictional data. The separate large-library and large-archive stress tests and the optional Foundation Models probe were excluded.

## P38-11 · Acceptance and repeat use

Compare with P38-01 using five first-time volunteers when available. Proposed targets are four unaided successes in five for save and retrieval, no additional import steps, one tap from result to original and zero false saved confirmations. Measure second-day saves and successful later retrieval over 14 days with opt-in feedback, accounting for opportunities. No tracking SDK. Test VoiceOver, larger text, small screens, reduced motion and interrupted animations. Report suggestion precision, missed matches, false merges, processing time, memory and cancellation for each range. Require zero overwritten original fields, unintended merges, duplicate entries or lost exclusions. Keep real-world accuracy and retention unclaimed until measured.

[Simulator results and pending volunteer protocol](P38_11_ACCEPTANCE.md). Both SE reading tests passed after the layout fix.
