# Task registry

> Historical evaluation tools, phase reports, and screenshots are available in Git at revision `e3c90e1`.

## Phase 43 · Everyday Refinement

Storage follow-up complete. Use a short Delete action and a count-aware confirmation explaining Recently Deleted.

[Completed on Simulator · scope, measurements and device checks](docs/PHASE43_EVERYDAY_REFINEMENT.md)

- P43-01 · Consistent operation feedback and undo.
- P43-02 · Transition continuity. Include the two motion passes below.
- P43-03 · Gesture arbitration, rapid reversals and interrupted transitions.
- P43-04 · Receipt detail readability and original navigation.
- P43-05 · Form focus, keyboard clearance and input.
- P43-06 · Interruption and failure recovery.
- P43-07 · English, Simplified Chinese and Traditional Chinese localization.
- P43-08 · Library performance at 100, 500, 2,000 and 10,000 synthetic receipts.
- P43-09 · Visual regression review across appearances, sizes and motion settings.

### P43-02A · Wallet entrance

On the first unlocked, populated wallet presentation of a cold launch, reveal the visible papers from behind the stationary pocket. The reference rises quickly, then spreads and settles over roughly half a second. Start with 0.42–0.50 s total, deriving each paper's travel from its final position. Keep paper size, depth order, lighting and toolbar positions stable. No artificial startup delay, extra haptic or flash of the finished stack. Resolve restored positions first. Skip empty wallets, direct routes and Reduce Motion. Never replay on foregrounding, switching wallets or returning from detail. A touch must take control without a jump.

### P43-02B · Horizontal switching

Follow-up implemented. Switch the selected dot and its haptic at 50% visible travel, including after release. Switch back below 47% to avoid repeated ticks at the midpoint. Keep the existing release decision.

First reproduce horizontal wallet paging with populated receipt stacks. Independently check any single-paper gestures and detail returns. Preserve direct tracking under the finger. P36 added interruptible velocity-based settling and P42 reduced redundant work. Neither establishes that the reported hitch is fixed. Compare finger release and frame intervals separately before tuning deceleration. Check whether the last animated frame matches the committed layout, including restored offsets, shadows, page dots and a single synchronized tick. Exercise slow drags, flicks, interrupted reversals, cancellation and both edges. Compare before/after recordings and frame times on the same fixtures. Physical 120 Hz and haptic checks require later device approval.

## Phase 42 · Premium Polish

- P42-01 through P42-07 · [Implementation and release checks](docs/PHASE42_PREMIUM_POLISH.md). Device profiling and publication remain separate.

## Phase 35 · Recognition

- P35-10 · Validate merchant and item selections independently. Keep uncertain headings available for explicit review. See [recognition notes](docs/PHASE35_RECOGNITION.md).
- P35-11 · Complete. [Isolated PaddleOCR simulator probe](experiments/paddle/README.md) for small and tiny, geometry and cancellation.
- P35-12 · Simulator quality comparison complete. [Paired results](docs/PHASE35_RECOGNITION.md#simulator-quality-comparison). Repeat inference and device profiling pending.
- P35-13 · Complete. [Printed totals and dates](docs/PHASE35_RECOGNITION.md#p35-13--totals-and-dates) rescored on frozen observations from three readers.
- P35-14 · Complete. [Item assembly and paired results](docs/PHASE35_RECOGNITION.md#p35-14--products-and-prices) across three readers.
- P35-15 · [Simulator hybrid comparison complete](docs/PHASE35_RECOGNITION.md#p35-15--decide-the-shipping-path). Keep Vision. Fresh purchases and device profiling remain release gates.
- P35-16 · [Apple Intelligence paired replay](docs/PHASE35_RECOGNITION.md#p35-16--apple-intelligence-and-vision) complete on simulator. Reject expanded item merges.
- P35-17 · [Vision scale and row alignment](docs/PHASE35_RECOGNITION.md#p35-17--vision-scale-and-row-alignment). Paired simulator replay complete. Retain the existing default.
- P35-18 · [Total localization](docs/PHASE35_RECOGNITION.md#p35-18--total-localization). Paired simulator replay complete. No accuracy gain. Retain existing parser.
- P35-19 · [High-resolution total rereads](docs/PHASE35_RECOGNITION.md#p35-19--high-resolution-total-rereads) complete. Retain single-pass Vision.
- P35-20 · [Failed total audit](docs/PHASE35_RECOGNITION.md#p35-20--failed-total-audit) complete on 11 failures. No production change.
- P35-21 · [Tilted total pairing](docs/PHASE35_RECOGNITION.md#p35-21--tilted-total-pairing) complete. One recovery, no losses on 24 development photos.
- P35-22 · [Cloud provider selection](docs/PHASE35_RECOGNITION.md#p35-22--cloud-provider-selection) implemented. Further OCR tuning deferred.
- P35-23 · [Custom Chat Completions](docs/PHASE35_RECOGNITION.md#p35-23--custom-chat-completions) with endpoint verification and separate Keychain storage.
- P35-24 · [Photo reader preferences and model discovery](docs/PHASE35_RECOGNITION.md#p35-24--photo-reader-preferences-and-model-discovery).
- P35-25 · [API connection check](docs/PHASE35_RECOGNITION.md#p35-25--api-connection-check). No cloud accuracy benchmark.

## Phase 35B · On-device receipt understanding

[Revised P35-26 through P35-35](docs/PHASE35_RECOGNITION.md#revised-tasks).
P35-26 and the two P35-27 generation comparisons are complete. Combined input
and OCRTool are deferred. [P35-28 stage trace](docs/PHASE35_RECOGNITION.md#p35-28--stage-trace) complete.
[P35-29 line controls](docs/PHASE35_RECOGNITION.md#p35-29--line-controls) complete.
[P35-30 resolution comparison](docs/PHASE35_RECOGNITION.md#p35-30--resolution-comparison) complete.
[P35-31 source replay](docs/PHASE35_RECOGNITION.md#p35-31--source-replay) complete.
[P35-32 purchase links](docs/PHASE35_RECOGNITION.md#p35-32--purchase-links) complete.
[P35-33 settlement and tax evidence](docs/PHASE35_RECOGNITION.md#p35-33--settlement-and-tax-evidence) complete.
[P35-34 local candidate selection](docs/PHASE35_RECOGNITION.md#p35-34--local-candidate-selection) complete.
AI recognition settings polish complete (single Provider menu and standard status text, Model card and three brand icons).
P35-35 deferred until new purchases are available. Further OCR tuning is paused.

## Phase 37 · Camera-first capture

[Plan and acceptance criteria](docs/PHASE37_CAMERA.md). Complete for the requested Simulator scope.

- P37-01 · Open the camera from + and preserve independent review shortcuts.
- P37-02 · Lay out Photos, shutter and Files on the capture surface.
- P37-03 · Handle system pickers, cancellation and review handoff.
- P37-04 · Preserve paused work, quick capture and session safety.
- P37-05 · Simulator checks passed. Physical camera checks deferred by request.

## Phase 41 · Data safety and sync

[Plan and acceptance criteria](docs/PHASE41_DATA_SAFETY.md). Prioritized before Phase 38. P41-01 through P41-07 complete for local and simulator scope. Live sync blocked.

- P41-01 · Complete. [Recovery audit and cross-key restore drill](docs/P41_01_RECOVERY.md).
- P41-02 · Complete. [Backup status and archive verification](docs/PHASE41_DATA_SAFETY.md#p41-02--backup-status-and-verification).
- P41-03 · Complete. [Recently Deleted and 30-day recovery](docs/PHASE41_DATA_SAFETY.md#p41-03--recover-accidental-deletions).
- P41-03A · Complete. [Local storage, largest receipts and safe cleanup](docs/PHASE41_DATA_SAFETY.md#p41-03a--storage-usage-and-management).
- P41-04 · Complete. [Private sync feasibility and key recovery decision](docs/P41_04_PRIVATE_SYNC.md). Live sync blocked.
- P41-05 · Complete. Incremental sync and offline replay with a fake transport.
- P41-06 · Complete offline. Conflict isolation, deletion markers and linked records.
- P41-07 · [Simulator acceptance complete](docs/PHASE41_DATA_SAFETY.md#p41-07--acceptance-and-rollout). Live rollout deferred. [Development provisioning blocked on Personal Team](docs/P41_04_PRIVATE_SYNC.md#development-signing-follow-up). Offline restart and fresh recovery drills passed.

## Phase 38 · Everyday receipts and product history

[Product plan](docs/PHASE38_RECEIPTS.md). Keep the existing import flow. Simulator acceptance complete. Device and volunteer checks pending.

- P38-01 · [Simulator baseline and import regression checks complete](docs/P38_01_BASELINE.md).
- P38-02 · One place for unfinished work (simulator complete)
- P38-03 · First use and save feedback (simulator complete)
- P38-04 · Find and show the original (simulator complete)
- P38-05 · [History discovery baseline](docs/PHASE38_RECEIPTS.md#p38-05--diagnose-missing-history-entries) (simulator complete)
- P38-06 · Manual organization preview (simulator complete)
- P38-07 · Candidate matching and privacy (simulator complete)
- P38-08 · Review groups and undo (simulator complete)
- P38-09 · History and compact summaries (simulator complete)
- P38-10 · Backup and cross-device continuity (simulator complete, offline only)
- P38-11 · [Acceptance and repeat use](docs/P38_11_ACCEPTANCE.md) (simulator complete)

## Phase 39 · Faster capture and review

[Implementation and checks](docs/PHASE39_CAPTURE.md). Physical integration remains a separate check.

- P39-01 · Capture and review cost audit.
- P39-02 · Lock Screen camera control with authentication.
- P39-03 · Control Center entry with single-use camera routing.
- P39-04 · Action button control, App Shortcut and Siri phrases.
- P39-05 · Optional continuous Quick capture and protected queue.
- P39-06 · Original snippet while editing linked fields.
- P39-07 · Continuous saved-draft review.
- P39-08 · Simulator regression, privacy and Release packaging.

## Phase 40 · Proof of purchase

[Implemented and verified in Simulator](docs/PHASE40_PROOF.md). Physical device checks pending.

- P40-01 · Audit and unify original, share and export entry points (simulator complete).
- P40-02 · Share original photos, original PDFs and digital receipts.
- P40-03 · Single receipt PDF with long receipt pagination.
- P40-04 · Multi-receipt PDF alongside ZIP and CSV.
- P40-05 · Preview and permanently mask sensitive areas on exported copies.
- P40-06 · Per-item warranties, notes and optional reminders.
- P40-07 · Item returns, partial returns and linked refunds.
- P40-08 · Upcoming returns and warranty deadlines in Wallets.
- P40-09 · Encrypted backup and restore for new records.
- P40-10 · Performance, privacy, accessibility and edge-case acceptance.

## Phase 36 · Product experience

- P36-01 · Complete. Interruptible wallet paging, reversal and velocity-aware settling.
- P36-02 · Complete. Settings consistency, available provider count and per-photo reader selection.
- P36-03 · Complete. Move typed searches off the main actor and reduce repeated matching.
- P36-04 · Complete. Purchase overview and annual archive follow the active wallet and filters, including the month jump back.
- P36-05 · Complete. Show backup stages and progress, check large file selections early and clarify retries.
- P36-06 · Complete in Simulator. 147 unit tests and ten UI workflows passed across scoped runs. Unsigned iOS Release build passed.
- P36-07 · Proposed. Clear Swift warnings and verify wallet gestures and haptic timing on a physical phone.

- Wallet feedback follows the displayed page. Simulator paging regression passed. Physical timing still needs verification.

## Phase 32 · From capture to retrieval

The wallet remains the home screen. Keep the paper projection, anchored open and return, native receipt swipes, pocket paging, section haptics and Reduce Motion path as interaction requirements.

- P32-01 · Separate search changes from wallet layout work. Group receipt actions, surface the next return in Wallets and expose encrypted Keep for later on Check photo.
- P32-02 · Encrypted v4 backups carry return deadlines and handled dates for new receipts. Existing receipts keep local decisions. Restored notifications default to off.
- P32-03 · One wallet action resumes a single item directly or opens To review for multiple items. Paused imports, waiting receipts and saved drafts keep independent storage and deletion rules.
- P32-04 · Quick capture encrypts a single camera image before on-device reading, returns to the wallet and restarts queued work on unlock. Results stay in To review until explicitly saved. AI consent remains per image.
- P32-05 · Paper review groups required fixes by field or item, separates optional checks and keeps the original one tap away. Existing wallet rules and manual overrides still apply. In one scripted Simulator run from paper review to saved detail, a clean fictional receipt took 1.56 s with zero corrections and a 36-item receipt took 9.10 s with one missing amount corrected. Includes UI automation delays, excludes recognition and does not measure human review speed.
- P32-06 · Search result menus open history, shopping, splits and return reminders. Matched items offer history and shopping inline. Detail tools collapse to circles when space is limited. Simulator coverage includes large text, contrast, query restoration and cancellation. Physical reach remains a device check.
- P32-07 · Verify the complete path on a populated wallet. Compare frame timing and memory with the baseline on the same phone, including fast scroll, cancelled swipes, keyboard transitions and return to the original paper.

### Screen and interaction design

| Surface | Main action | How it should feel |
| --- | --- | --- |
| Wallet | Capture or pull out a receipt | Keep the pocket, paper depth and exposed item text. Show a single resume control only when work is waiting. Remember each wallet’s position. |
| Wallets | Switch collections | Keep material previews and counts together. Give the nearest deadline a date and merchant. Show completed returns on demand. |
| Capture | Keep the photo or read now | Give the photo most of the space. Keep editing tools within reach. Offer privacy controls only on the AI route. |
| Review | Resolve a specific issue | Use the same paper as the reader. Jump from each issue to its line, show the source on demand and keep edits reversible. |
| Search | Find the purchase | Search across wallets, show the merchant and amount first, then the matched line. Restore the query and scroll position on return. |
| Receipt | Read and act | Keep prices aligned and secondary information quiet. Put organize, returns, storage and destructive actions in separate groups. Reserve space for floating controls. |
| History and shopping | Recall or buy again | Show the last comparable unit price with its date and source. Preserve the path back to the exact purchase. |
| Split and reimbursement | Settle or share | Keep person-first assignment, highlight remaining items, lead completed splits with amounts and preview exports before sharing. |
| Settings and recovery | Control defaults and data | Keep appearance and haptics easy to reach. Put provider setup, encryption and recovery details behind their own entries. |

### Engineering boundaries

- Keep scroll geometry, paper transforms and haptic thresholds local to the wallet. Search owns its results and return anchor. Only purchase, filter, calendar or wallet changes should rebuild the stack.
- Move import scheduling and checkpoint recovery behind a dedicated coordinator as the queue evolves. Keep the encrypted store authoritative and make retries idempotent. Locking must cover previews and invalidate late callbacks.
- Keep a single receipt identity across wallets, linked refunds, notes, shopping and split views. Derive summaries from saved records. Share formatting and row components across review, detail and export without applying screen-only effects to exports.
- Use native navigation and swipe actions. A short swipe reveals an action, a full swipe archives or requests deletion, and a cancelled gesture keeps the original position. Keep the simpler Reduce Motion transition and accessibility actions.

## Recent shipped work · Phases 29–31

PDF import and sharing, notes, tags, reimbursement export, custom wallets with rules and encrypted backup, an offline sample, return deadlines, linked refunds and manual return handling are in main.

## Phase 28 · Shopping List

P28-01 · An isolated native prototype verified the wallet entry, adding from purchased items, and check-off at the largest Dynamic Type size.

P28-02 · Shopping List opens from the wallet, including empty wallets. Manually added items support name and quantity edits, check-off and uncheck, and swipe removal with undo. The list is persisted in the encrypted local store. Scoped Simulator UI and storage tests verified restart, the largest Dynamic Type size, concurrent writes, rollback, and existing receipt backup compatibility. The unsigned iOS Release build passed.

P28-03 · From a saved line or a search result’s context menu, Add to Shopping List copies the name with a planned quantity of one and retains the exact receipt and line IDs. Repeating the action finds the existing entry and preserves edits and check status. Receipt references show a recorded unit price only when a unit is present and open the highlighted source line and original image. A deleted source leaves the shopping item and shows the reference as unavailable. Scoped Simulator UI and storage checks and the unsigned iOS Release build passed.

P28-04 · Encrypted backups now include the Shopping List. Restore previews new and existing shopping items and adds missing entries alongside receipts in one transaction. Existing item edits and check status are preserved, and linked items still open the exact restored purchase. Receipt-only archives keep the v1 format, and backups with shopping items use v2. Twenty storage checks, three Simulator backup workflows, and the unsigned iOS Release build passed. Phase 28 is closed in Simulator.

## Phase 27 · Receipt and wallet appearance

P27-01 · Native light and dark prototypes for completed split and purchase history passed six targeted Simulator checks. The owner chose the original split appearance.

P27-02 · Display & feedback offers independent receipt paper and wallet color presets. Paper offers Automatic, White, Cream, and Charcoal. The wallet offers Brown, Ivory, and Black. Existing paper choices decode with the original brown wallet. Four Simulator UI checks covered appearance, restart persistence, Settings order, and maximum text size. Three storage and backup checks and the unsigned iOS Release build passed.

P27-02 follow-up · Paper and wallet presets use dedicated native selection pages with color swatches and a checkmark. A saved change returns to Settings. Five focused Simulator checks covered the Settings layout, preset persistence, the largest Dynamic Type size, and returning to the wallet. The unsigned iOS Release build passed.

P27-03 · Purchase History highlights the selected purchase on the chosen receipt paper. Other purchases use a native list with merchant names and right-aligned totals and unit prices. Six targeted Simulator checks across scoped runs covered purchase details, comparison, return navigation, and long merchant names at the largest Dynamic Type size. The unsigned iOS Release build passed.

P27-04 · Search puts the merchant and the applicable amount at the top of each result. Item matches show the item total, highlight literal matches, and show the matched code when relevant. Merchant matches show the receipt total. Six Simulator checks across scoped runs covered source evidence, the 500-receipt list, filters and return position, late receipt lines, and the largest Dynamic Type size. The unsigned iOS Release build passed.

P27-05 · Phase 27 closed with a fictional 500-receipt walkthrough. Opening a related purchase and backing out restores the selected history entry, highlighted line, filtered result position, query, and wallet. The search field and clear button now have separate hit regions beneath the glass background. Scoped Simulator checks covered this round trip, filter recovery, keyboard dismissal, wallet position, appearance presets, and maximum Dynamic Type. The unsigned iOS Release build passed. Physical iPhone verification was skipped at the owner's request.

## Phase 26 · Wallet and reader refinements

P26-01 · Two native prototypes were evaluated on an isolated iPhone 15 Pro Simulator with fictional receipts. The owner selected Tactile.

P26-02 · Adopted the Tactile wallet, paper and lighting. Regular reading uses labeled Split and Edit actions, with outstanding review and edit recovery kept prominent. Search opens a matched item in view, puts Purchase history beside that item, and shows matched evidence through the single Original action. The search clear button has a full 44-point target. Seven targeted Simulator checks passed across scoped runs. The unsigned iOS Release build passed.

P26-03 · Wallet shows one primary import action. Continue import resumes the current photo. When no import is underway, Review next photo opens the oldest waiting image. The adjacent menu opens the waiting list and the available intake options. The leather pocket shows a separate saved-draft count. Waiting photos can be previewed while an unfinished import is preserved. Saving a receipt still offers a direct route to the next photo. Three targeted Simulator UI checks and eleven inbox and import workflow regressions passed. The unsigned iOS Release build passed.

P26-04 · Assignment has one Apply selection action, with Cancel returning to People. Split options holds Original and Save for later. When a tax needs an explicit choice, the tax action takes priority. When allocation is complete, the amounts appear before the Confirm amounts action. Saved splits keep their per-person amounts and Copy and Share actions. Nine targeted Simulator UI checks and 30 split calculation and persistence tests passed across scoped runs. The unsigned iOS Release build passed.

P26-05 · Settings puts receipt paper and haptics first, with AI connection status in Receipt reading. Privacy & data groups Face ID and a single Encrypted backups entry for export and restore. Wallet information holds the swipe gestures and draft instructions. Ten targeted Simulator UI checks passed across scoped runs, including the largest accessibility text size, and the unsigned iOS Release build passed.

P26-06 · Eleven targeted iPhone 15 Pro Simulator UI checks passed across scoped runs with fictional receipts. Wallet and Search kept the expected position and query on return, including an older long receipt with and without Reduce Motion. The walkthrough covered an interrupted import, the waiting-photo and draft routes, split cancellation and saved amounts, and Settings and backup navigation. The import-to-search regression now uses the merchant correction on the review paper and verifies the saved split after relaunch. Physical iPhone acceptance is pending.

## Phase 25 · Collect receipts now, read them later

P25-01 · Consecutive Photos shares verified in Simulator. One of three photos can wait in the existing inbox. P25-02 · The bounded inbox for individual shares is implemented. P25-03 · Multiple photos can be queued in one share. P25-04 · Wallet shortcuts, queue previews, and pausing an unfinished import are implemented. P25-05 · The in-app photo picker adds ordered batches to the same inbox. P25-06 · A newly saved receipt can open the next waiting photo directly. P25-07 · Multiple images from Files use the same inbox. P25-08 · Exactly matching photos are skipped at intake with a visible count. P25-09 · The mixed-batch Photos workflow and 11 focused regressions passed in Simulator. Physical iPhone acceptance is pending. [Plan and verification](docs/PHASE25_DEFERRED_RECEIPT_CAPTURE.md).

## Phase 24 · Faster receipt import

P24-01 · Camera and Photos share baseline verified in Simulator. P24-02 · Direct reading choices on Check photo are implemented and verified in Simulator. P24-03 · Import waits profiled in Simulator. P24-04 · Concurrent camera handoff implemented and verified in Simulator. Physical iPhone acceptance is pending. [Plan and results](docs/PHASE24_IMPORT_SPEED.md).

## Phase 23 · Wallet, reading, and review

P23-01 · The Paper First layout with the Leather Pocket material is implemented and verified in Simulator. P23-02 · The Wallet-to-reader transition is refined and verified in Simulator. P23-03 · Paper-first receipt review is implemented and verified in Simulator. P23-04 · Search highlighting, result restoration, and split layout are implemented and verified in Simulator. Design and verification.

## Phase 22 · Import from the iOS share sheet

P22-01 · The existing Photos and Files import baseline is complete. P22-02 · The one-image share-sheet prototype passed native Simulator tests from Photos and Files and a signed iPhone build. P22-03 · Check the workflow during everyday use once the owner requests a device update. Audit, prototype, and next decision.

## Phase 21 · Purchase follow-up

P21-01 · The purchase-evidence baseline is complete in Simulator. The selected experiment is an optional return reminder. P21-02 · The optional return reminder prototype is implemented and verified in Simulator. P21-03 · The owner skipped the device walkthrough. Physical notification delivery and routing remain unverified. P21-04 · Review personal use before expanding. Audit and roadmap.

## Phase 20 · Recover interrupted edits to completed receipts

P20-01 · The edit interruption audit is complete in Simulator. P20-02 · Local encrypted edit recovery and Continue editing are implemented and verified in Simulator. P20-03 · The owner skipped the walkthrough and moved to Phase 21. Physical edit recovery remains unverified. Audit and scope.

## Phase 19 · Finish drafts and recover searches · Closed in Simulator

P19-01 · Saved-draft resumption and empty filtered search baselines are complete in Simulator. P19-02 · The Needs review shortcut is complete in Simulator. P19-03 · One-tap purchase-filter recovery is complete in Simulator. P19-04 · Combined verification passed in Simulator with the same fictional fixtures and both measured shortcuts. Roadmap and results.

## Phase 18 · Everyday interface refinements · Closed in Simulator

P18-01 · Purchase history and the price comparison chooser. P18-02 · Active search filters. P18-03 · Unfinished import choices. P18-04 · Combined verification passed in Simulator and corrected the unfinished-import actions at the largest text size. Roadmap and findings.

## Phase 17 · Everyday experience, quality, and useful features · Closed in Simulator

P17-01 · Five-journey baseline is complete in Simulator. Direct access to source-backed correction is the first priority. P17-02 · Import and review is complete in Simulator. A required line can open source-backed correction directly from the review prompt. P17-03 · Duplicate import guidance is complete in Simulator. Exact photos offer the saved receipt before reading, and matching receipt details offer a choice before saving. P17-04 · Archived receipt discovery is complete in Simulator. Empty searches can include eligible archived matches in one tap. P17-05 · Everyday quality is verified in Simulator. The owner skipped the signed iPhone walkthrough and moved to Phase 18. Closeout and pilot decision. Archive search and verification. Duplicate import and verification. Required line correction and verification. Roadmap · Measured baseline and priorities.

## Phase 16 · First receipt and everyday use · Closed in Simulator

Phase 15 is closed. P16-01 is complete in Simulator. The first run reached review through system Photos and on-device OCR without an AI key. A merchant outside the local directory initially blocked finalization. Restoring the import, correcting that one field, saving and locating the receipt after relaunch passed. Four existing camera and browsing checks also passed. Audit and proposed priorities.

P16-02 · First receipt is complete in Simulator. The required merchant check offers original header choices and keeps Cancel transactional. Both fictional Photos imports saved and reopened from item search. Implementation and verification. P16-03 · Recovery and data preservation is complete in Simulator. A failed initial import checkpoint can recover, and a fictional wallet retained its original photos, drafts and splits through an in-place update and encrypted backup restore. Recovery and verification. P16-04 · iPhone candidate and walkthrough was skipped at the owner's direction. P16-05 · Closeout is complete. The remaining phone checks carry forward to a separately approved candidate walkthrough. The pilot decision moves to P17-05. Closeout and device checks.

## Phase 14 · In progress 2026-11-20

P14-01 through P14-05 are complete in Simulator. P14-06 passed the Simulator walkthrough at 10, 50, 200 and 1,000 fictional receipts, plus targeted long-receipt and accessibility checks. The owner previously verified the search-dismissal fade on iPhone. The new build’s physical walkthrough is pending. Scale samples and walkthrough.

## Phase 13 · 2026-11-14

The existing wallet, library and lock design was retained after P13-01. P13-02 Capture to Save, P13-03 Read, Correct & Share, and P13-04 History & Split are complete in Simulator. P13-05 iPhone Walkthrough is underway. The owner confirmed the updated app opens and existing receipts are visible. Remaining physical-device checks are pending. Plan and owner checks.

## Phase 5 · 2026-10-16

P5-01 was approved in Main and is complete as a frozen-evidence diagnostic task. Production recognition is unchanged. The failure map inventories all strict field discrepancies and explicitly separates source/identity uncertainty from confirmed parser omissions. Existing five receipt references and two checked Costco transcripts are retained; no repeat labeling required to proceed. Phase 5 plan · Findings and verification. P5-02 is approved and complete as bounded summary-label/boundary hardening, with no measured accuracy gain on the five exposed receipts. Results. P5-03 is complete as bounded purchase assembly: one additional source-backed candidate has an agreeing amount but unresolved description text; exact-pair accuracy is unchanged. Evidence and residual. P5-04 merchant resolution is approved and complete as bounded header/alias hardening: all five prior drafts and source memberships are preserved, with unchanged accuracy. Results. P5-05 is approved and complete: focused correction routing, source highlights and transactional rereading verified. Results. P5-06 is approved and complete as a development evaluation on frozen P5-05 source: 87 native, 18 scorer, three private hosted and five fictional UI methods pass. Automatic exact scores remain unchanged; suggested-region rereading adds no amount recovery, and the accuracy gate is not met. Further implementation requires a separately approved task. Evaluation.

## Current direction · 2026-10-15

The user accepts Phase 3 based on their Simulator check and moves on; a Phase 3 phone update/walkthrough is no longer the next prerequisite. Phase 4 **P4-01 is approved and verified**, with primarily Simulator-based receipt-accuracy testing and a read-only planning subagent explicitly requested. Follow the Phase 4 proposal. P4-01 completed the actual Simulator import baseline and failure map. P4-02 is now verified: automatic correction-on adds one exact purchase amount, broad regions regress, and checked Costco text retains the same 33/37 result. P4-04 interpretation/field conversion is complete as a bounded implementation before P4-03; see results. P4-03 is complete as a verified bounded engine; automatic promotion rejected because no safe gain was found and median latency increased. Normal imports retain one read. See results. P4-05 is complete: targeted, source-backed region rereading with nested Apply/Cancel is verified (93 native tests passed, one hardware-only skip, and two UI tests passed). See [targeted rereading](docs/TARGETED_REREADING.md). P4-06 is approved and complete as a development-set evaluation on the user-selected five previous receipts: 10 stable imports, no change from P4-04, no additional amount recovery from suggested regions, and passing focused workflows. The accuracy/independent-validation gates are NOT met; this is not an accuracy-approved v0.4 release. See acceptance results. Further recognition changes require a separately approved task. Existing five receipts are development data. Main remains the sole user coordination point, with on-device recognition and private evidence preserved. Historical phone-measurement limitations below remain limitations, not failed prerequisites or newly passed checks. P4-01: 10 successful imports, five stable repeat pairs and preserved draft round trips; parser purchase recovery 53/66, three currency-unresolved receipts, zero fully correct receipts and zero held-out purchases. Measured report. P4-04 now changes production field interpretation and draft currency context; OCR configuration remains unchanged.

Main coordinates Sliplet. All Phase 1 and Phase 2 work chats are archived; their historical records below remain available. The user authorized the complete Phase 3 UX audit and repair pass in Main on 2026-10-12. No new chat or agent is required. Subsequent work still needs Main/user approval; Main owns verification and signed commit/push.

## Phase 3 — native interaction and responsiveness

- Previous task: approved icon installed in place, signed milestone `7507acf`; initial three phone checks passed. Phase 2 backup/accuracy/timing observations remain open.
- Authorization: audit the whole app, design the repair plan and implement it; explicit user instruction on 2026-10-12.
- Scope: 21 findings and acceptance plan. Review confirmation/no-op editing, continuous reverse swipes, retained reader/scroll state, bounded background original rendering and cold indexing, incremental search, native split navigation/save state, adaptive keyboard/bottom actions, truthful storage copy, accessible paper semantics and unobstructed search.
- Sequence inside Main: P3-01 audit/baseline; P3-02 review/swipe; P3-03 rendering/index performance; P3-04 native navigation/layout; P3-05 regression and phone walkthrough. These are internal steps, not separate chats.
- Candidate: project defaults v0.3/build 4, stable app/storage identities and existing local signing settings. No normal-store reset, phone install or private-data publication.
- Acceptance: 147 unit passes / one hardware skip; final 13/13 native methods and 30 distinct native passing outcomes across scoped runs; signed 0.3/build 4 candidate verified. Exact evidence. Implementation complete; physical smoothness, VoiceOver and practical phone acceptance remain separate. Next proposed task is an approved in-place phone update and guided UX walkthrough.


## T01 — 01 · Xcode and SwiftUI foundation

- Status: complete and accepted after main-chat review (2026-10-08)
- Goal: Verify the Mac development environment and build the smallest native app foundation.
- Why: Simulator AI availability and the toolchain must be demonstrated before relying on them.
- Dependencies: none
- Implementation scope: Verify full Xcode 27, iOS 27 runtime and toolchain selection. Check current Apple guidance before changing toolchain configuration. After the runtime finishes, create a single SwiftUI iPhone app and test target. Add a privacy-safe debug harness that checks Foundation Models availability and generates a response from a synthetic prompt. Confirm an imported synthetic image can run through Vision. Define logical domain, recognition, parsing, persistence and UI folders; avoid a monorepo. Add minimal build/test instructions. Use stable supported APIs and verify against the installed SDK. Initialize Git with private-data exclusions if no Git repository exists.
- Acceptance criteria: App builds and launches in the simulator; Foundation Models either demonstrably generates a synthetic response or produces a precisely documented unavailability reason; Vision accepts a synthetic image; a basic test runs; build commands and versions are recorded.
- Tests: Simulator build and launch, synthetic Vision/Foundation Models smoke checks, test-target execution. Do not log receipt content.
- Risk/notes: iOS 27.0 runtime installation verified (build 24A434). Xcode exists at /Applications/Xcode.app, version 27.0; xcode-select still points to /Library/Developer/CommandLineTools, so use DEVELOPER_DIR or explicit tool paths. Host availability and actual simulator generation are verified available; simulator evidence is recorded below. Mac: M5 Pro, 24 GB, macOS 27.0.1. Do not install software, update macOS or change Apple Intelligence settings without the user's explicit instruction.
- Acceptance evidence: Debug/Release simulator builds and launch passed on iPhone 18 Pro, iOS 27.0 (24A434); local Foundation Models available and generated 39 characters; synthetic Vision PNG matched expected text; 3 XCTest tests passed, 0 failures/skips. Commands, limitations and evidence: docs/FOUNDATION.md.
- Chat: 01a117d0-a07f-7ec2-8b4a-4d20ec8fcc67 (local; implementation complete); archived 2026-10-09

## T02 — 02 · Wallet interface concepts

- Status: complete and accepted; user selected Paper lift (2026-10-07)
- Goal: Resolve the wallet interaction and receipt organization before implementing the main screens.
- Why: The user wants receipts to pull out of a wallet, with usable navigation when there are many receipts.
- Dependencies: none
- Implementation scope: Develop two reviewable concepts: a restrained wallet pocket and a more tactile paper/wallet version. Show recent receipts, opening a receipt, editing, processing/error states, all-receipts browsing, empty states and search. Check collections containing 5, 50 and 500 synthetic receipts. Use month grouping and merchant filters as the starting organization; multiple named wallets remain exploratory. Provide accessible tap alternatives to dragging, Dynamic Type, VoiceOver labels and Reduce Motion behaviour. Save standalone design artifacts and recommendations under docs/design; do not modify production app source. Ask the user to choose the direction before production UI implementation.
- Acceptance criteria: Both concepts are reviewable, large-collection browsing is clear, primary actions remain accessible, and a design choice or pending preference is recorded.
- Tests: Visual review at small/large screen and text sizes, reduced-motion interaction review, 5/50/500-receipt navigation walkthrough.
- Acceptance evidence: Two interactive browser concepts, Pocket and Paper lift, share a consistent simplified receipt layout. 124 focused browser checks passed across collection sizes, search/filter/source access, edit/reconciliation, recovery, keyboard/tap/pull and reduced motion; final screenshots visually reviewed. Native Dynamic Type/VoiceOver and device performance remain T05/T07 checks. Design preview and handoff. User selected Paper lift, with restrained layer shadows and native Liquid Glass navigation/buttons required for T05.
- Risk/notes: Use synthetic receipt content. User approved a minimalist native iOS 27 direction with subtle depth and one simplified, consistent digital receipt format across stores. The two concepts explore interaction within that direction. Original evidence remains separately accessible. No logo or multiple-wallet decision is approved yet. Initial retailer scope is No Frills, Costco and T&T.
- Chat: 01a117d0-a6c8-7d91-bc1c-86b6ad3e6a14 (local; design artifacts complete); archived 2026-10-09

## T03 — 03 · Apple receipt extraction evaluation

- Status: complete and accepted after main-chat review (2026-10-08)
- Goal: Choose a receipt recognition approach using measured evidence.
- Why: API availability does not demonstrate receipt accuracy; the cost of corrections determines usability.
- Dependencies: T01
- Implementation scope: Build an isolated evaluation harness, not production app screens. Compare Vision plus deterministic parsing, the same OCR enriched by Foundation Models, and supported iOS 27 image-assisted Foundation Models extraction. Keep all benchmark execution on device/Mac; explicitly select a local model and avoid automatic cloud routing. Use the same consented private receipt corpus with expected merchant/date/items/amounts/taxes/total; start with 3–5 per retailer if available and expand toward about 30. Use synthetic fixtures while waiting for real images and label them clearly. Exercise long receipts, discounts, quantities, weighted items and mixed-language text where present. Save aggregate results, parser versions, device/OS and reproducible commands. Keep inputs, OCR, generated receipt content and participant identities out of logs. Verify output against source and never let a model compute money allocations.
- Acceptance criteria: Reproducible comparison reports field and item amount accuracy, omissions/invented lines, reconciliation rate, latency and correction burden; recommended approach and fallbacks are documented in an OCR ADR. Synthetic-only evaluation is explicitly provisional, not a claim of real-receipt support.
- Tests: Golden-corpus regression, malformed/model-unavailable output, repeatability and supported-language checks, context limits on long receipts.
- Acceptance evidence: Five independently human-verified receipts (2 Costco, 2 No Frills, 1 T&T), matched to original-image hashes, plus six fictional image fixtures. Main chat independently passed all 14 regression tests, verified final source hashes and reproduced the published human-scored aggregate. Mac local-model runtime and synthetic browser checks passed. Vision plus deterministic parsing recovered 57/66 exact purchase amounts; model paths recovered 33/66 and 26/66 after source validation. Report and decision: docs/OCR_EVALUATION.md, [ADR 002](docs/adr/002-receipt-recognition.md).
- Risk/notes: Select Vision plus deterministic parsing for the manual-review demo. No approach fully reconciled any of the five real receipts without correction; the selected route matched only 2/5 totals. Mandatory correction, visible missing fields and deterministic reconciliation remain T05 requirements. Five receipts do not establish broad retailer accuracy. Correction counts are proxies; actual human correction time and adjudicated invented-content counts remain unmeasured. Image/OCRTool model evaluation ran on the Mac; Apple documents OCRTool as unavailable in Simulator. Raw receipts, OCR, proposals and checked references stay private and ignored. No production app changes in this task.
- Chat: 01a117d0-ae9f-7dc3-bcd2-bd84dda035b2 (local; evaluation complete); archived 2026-10-09

## T04 — 04 · Receipt schema and local storage

- Status: complete and accepted after main-chat review (2026-10-08)
- Goal: Persist receipt records and original evidence safely across app restarts.
- Why: The demo must retain purchases, preserve evidence and avoid data loss during edits/deletion.
- Dependencies: T01
- Implementation scope: Implement Swift domain models and a single local persistence approach with explicit schema migrations. Evaluate encrypted SQLite or a mature alternative; document actual protections, key storage and image storage rather than claiming encryption without verification. Store money as Int64 minor units; represent quantities/rates without binary floating-point money arithmetic. Preserve raw OCR/parser evidence and user edits without overwriting originals. Use UUIDs and timestamps suitable for future sync without building sync. Implement transactional receipt CRUD, asset ownership and cleanup, restart recovery and versioned migrations. Distinguish sync tombstones from user deletion; document local purge and backup behaviour. No receipt content in logs or source-controlled private fixtures.
- Acceptance criteria: A synthetic receipt and original asset survive restart; edits preserve extraction provenance; deletions leave no orphaned image or searchable record; selected database protection and missing-key behaviour are verified; migration preserves existing receipts.
- Tests: CRUD/restart, atomic write failure or recovery, migration preserving data, missing-key handling if encryption selected, deletion/asset cleanup and protection verification.
- Acceptance evidence: Exact Swift money/quantity/date/evidence models; append-only corrections; system SQLite with CryptoKit AES-256-GCM receipt and image payloads; real non-sync Keychain key; transactional CRUD and v1→v2 migration. Main-chat review checked source hashes, actual xcresult (27 passed, 0 failed, 1 hardware-protection skip), signed simulator entitlements and Release signature. Separate-process synthetic evidence verified original/image/revision survival, hot-journal rollback and zero receipts/assets after deletion. [Storage verification and T05 handoff](docs/STORAGE.md), [ADR 003](docs/adr/003-local-receipt-storage.md).
- Risk/notes: Payloads are encrypted, but SQLite structure, UUIDs and update metadata remain visible. Simulator cannot demonstrate physical lock/file-protection enforcement; verify on the later phone phase. Receipt store is excluded from ordinary backup; no export/restore yet. T05 must open only when protected data is available, close/release the actor and drop decrypted buffers on background/protected-data loss, expose missing/wrong-key failures without reset and explain local data-loss behavior. No cloud/accounts/E2EE; extraction/design artifacts unchanged.
- Chat: 01a117d0-b64b-7c00-baeb-66673db8436a (local; implementation complete); archived 2026-10-09

## T05 — 05 · Import, review and save receipts

- Status: complete and accepted after main-chat review (2026-10-08)
- Goal: Deliver the first usable receipt workflow in the iPhone simulator.
- Why: Importing, correcting and saving real receipts is the core product loop before adding camera capture.
- Dependencies: T01, T02, T03, T04
- Implementation scope: Integrate photo import, the selected local recognition/parser pipeline, truthful processing states, fast merchant/date/item/amount edits, add/remove lines, reconciliation feedback and saved receipt detail. Preserve the original image and offer side-by-side or quick source access. Display uncertainty without treating LLM-generated confidence as calibrated confidence. Handle cancellation, permission denial, failed OCR, unavailable AI and interrupted work. Import real receipt images from a private Mac folder via simulator Photos/photo picker. Build the chosen wallet design after user selection. Do not add physical camera capture yet. Keep capture as an input boundary for the later phone phase.
- Acceptance criteria: A real supported-store image can be imported, reviewed/corrected, saved, reopened after restart and deleted; mismatches and missing fields remain explicit; manual correction is available if AI/OCR fails; interaction remains usable with many receipts.
- Tests: Simulator end-to-end import/edit/save/restart/delete; cancellation and failure cases; correction usability with private No Frills/Costco/T&T images; accessibility and reduced-motion checks.
- Risk/notes: T01–T04 dependencies accepted. User approved Save draft for incomplete/unreconciled receipts; drafts remain Needs review, and finishing requires explicit source review and exact reconciliation. Field edits invalidate prior confirmation. Paper lift selected: retain layer shadows and use native Liquid Glass navigation/buttons with accessible alternatives; browser previews approximate the design only. T03 selected Vision plus deterministic parsing with mandatory correction and reconciliation; model paths remain evaluation-only. Follow T04's storage lifecycle, provenance, key-failure and backup handoff in docs/STORAGE.md. Do not claim a finalized test version from synthetic examples alone.
- Acceptance evidence: Native system photo selection and keyboard editing; Paper lift/shadows/native Glass; source zoom/linked geometry; exact reconciliation and draft/finish gates; encrypted save/restart/revision/delete and lifecycle revocation. Main chat independently checked actual xcresults (43 unit passes, 1 hardware skip; 2 synthetic workflow passes before the final cosmetic button fix; 3 final accessibility/interaction passes), matching final accessibility source hashes, Release build/signature/Debug-control exclusion, and five private reference-assisted round-trip reports (2 finished, 3 drafts; original bytes/parser preserved). Reviewed synthetic native screens and 14 individually measured/classified simulator contrast exceptions; no full-device accessibility certification. Demo report and limits.
- Chat: 01a117d0-be03-7d12-8ea8-55d5349c89b7 (local; implementation complete); archived 2026-10-09
- User-requested design follow-up (2026-10-08): main chat redesigned the native wallet/review/detail navigation after screenshot feedback. One labeled import control, compact layered artwork, explicit All receipts navigation, a single Original control, clearer review hierarchy and accessible deletion. Seven new native checks and a fresh Release build passed. Design audit and current screenshots. T06 still awaits approval.

- Wallet interaction follow-up (2026-10-08): the user requested a complete chronological paper stack, in-place expansion/return, long-preview fades, per-layer shadows and configurable reveal-then-tap swipes. Archive/star semantics were confirmed. Prior empty-wallet artwork restored. [Wallet design and verification](docs/WALLET_DESIGN.md). Verified with 47 unit passes, 11 native UI passes and one hardware-only skip; fictional screenshot/motion evidence and eight narrowly documented contrast exceptions are recorded. Design review remains pending. The subsequent visual refinement corrects shadow clipping, synchronized growth/return, swipe control expansion and the light crown; latest evidence is linked in the design report. T06 is not dispatched by this follow-up.

- Bottom pocket/date follow-up (2026-10-08): fixed bottom wallet, independently scrolling tilted papers, soft top/bottom fades and a measured joint end bounce. Original depth persists throughout return. Native calendar review preserves unknown dates unless explicitly confirmed. Verified with 48 unit passes/one hardware skip, ten native passes and targeted final flow/bounce reruns. Current evidence and exact scope. Release installed; design review and T06 approval remain pending.

- Screen-edge/small-stack follow-up (2026-10-08): Settings-inspired native soft effects under system bars replace the center mask. One/two/three papers remain tucked 32 points into the pocket, with a separate non-interactive backing and actual Import tap checks. The collection List's hard clip and blank bottom spacer are removed. Eleven unique native cases verified across the full run and targeted final audit; twelve narrow documented contrast exceptions, zero unresolved findings. Historical unit baseline unchanged. Final sources and exact scope. Design review and T06 approval remain pending.

- Leather wallet/paper appearance follow-up (2026-10-08): landscape cognac pocket with scooped mouth, welt, stitching, grain and subtle pressed mark. The rear panel stays behind receipts and the front ahead of them, including transitions. Settings persists Always white or Match appearance without changing system chrome. Legacy preferences remain readable. Forty-nine unit passes plus one hardware skip; twelve unique native cases verified across full run and focused layer rerun, including rendered occlusion, preference relaunch and prior interactions. Twelve existing narrow contrast exceptions, zero unresolved findings. After removing the rear panel’s clipped outer shadow, three affected rendering/transition cases passed again with final app sources; the other native checks precede this cosmetic change. Exact scope and previews. Design review and T06 approval remain pending.

- Elastic stack/sample follow-up (2026-10-08): continuous screen-space projection spreads papers near the upper-third reading zone and squeezes them near the wallet, preserving native scroll/return depth and the joint end spring. Immutable render snapshots support resets/deletions; only visible projected papers render. Accessibility/Reduced Motion retain regular layout. Ten clearly marked fictional receipts appended to the normal Simulator wallet, preserving existing records/preferences and proving zero duplicate additions on relaunch. Fifty-one unique unit passes plus one hardware skip; thirteen unique native cases pass with final app sources across disjoint runs, plus a recorded-motion rerun. Twelve unchanged contrast exceptions, zero unresolved findings. Verified Release installed and normally launched. Exact scope and evidence. Design review and T06 approval remain pending.

## T06 — 06 · Exact item-level bill splitting

- Status: complete and accepted, including the wallet-transition refinement through T07 approval (2026-10-08)
- Goal: Assign purchases to local people and share cent-exact results.
- Why: Splitting provides immediate value for scanning a receipt.
- Dependencies: T05
- Implementation scope: Implement a pure Swift money/split engine before wiring its UI. Support one-person item ownership and equally shared items, explicit allocation policies for receipt discounts/taxes/deposits/adjustments and deterministic largest-remainder rounding with stable tie-breaking. Use tax markers when available; expose a documented fallback when applicability is unknown. Require complete assignments and resolution of unexplained receipt discrepancies before finalized output. Persist participant assignments and generate a human-readable copy/share summary. Recompute when receipt data changes. Quantity splitting is optional and must not delay the basic workflow.
- Acceptance criteria: Every finalized split exactly matches the receipt total, assignments and fallback policies are visible, invalid inputs cannot silently finalize, and shared summaries contain the chosen amounts/items without requiring participant accounts.
- Tests: Odd cents, three people, shared and individual items, taxable/non-taxable lines, discounts/coupons, deposits/tips, negative adjustments, zero-value bases, repeated deterministic output, overflow/bounds and sum invariants.
- Risk/notes: No model-generated arithmetic, settlement/payment integration or collaborative accounts. Clipboard/share is explicit user action; no participant data in telemetry.
- Verification evidence: 73 unit passes and one hardware-only skip; 40/40 independent allocator oracle; 19 unique native cases across explicitly scoped runs, including all six split cases and three final wallet-shadow cases. Final strict structural checks pass with zero waivers; six precise contrast findings are individually classified. Release signature/Debug exclusion and unchanged twelve normal encrypted receipts verified. [Split contract](docs/SPLITTING.md), actual evidence. Planned commit: `feat: add exact receipt splits and soften wallet shadows`.
- Chat: 01a117d0-d507-7bf0-a9cc-c6f6724d16a0 (local; implementation and verification complete, handoff ready); archived 2026-10-09

- Wallet-transition follow-up (2026-10-08): tap-time projected positions and one visible sibling set replace mixed live/overlay departures. Papers above exit upward; lower papers and wallet exit downward; all fade and reverse together. Bounded completion and isolated detail scrolling reduce return work. Seven affected native cases, two geometry unit cases and a recorded repeat passed with final sources; 13/30-paper OCR/return checks and 50-millisecond motion review verify the result. Signed Release installed; all twelve encrypted normal receipts/originals/preferences unchanged. Evidence. T07 remains unapproved.

## T07 — 07 · Purchase history and local search

- Status: implemented and independently verified; user review pending (2026-10-08)
- Goal: Find an old item or merchant and reopen its original receipt.
- Why: Search supplies the long-term purchase-memory value and completes the first imported-image demo.
- Dependencies: T04, T05
- Implementation scope: Implement efficient chronological history and local full-text search over merchant, raw description, corrected/normalized description and SKU where available. Integrate month grouping and merchant filters from the chosen wallet design. Search should support supported multilingual text and common abbreviations without embeddings. Keep indexing consistent on save/edit/delete. Open a result to its receipt/item and original evidence. Review complete imported-image demo including splits once T06 is done and record remaining issues before physical-camera testing.
- Acceptance criteria: Saved purchases are findable by merchant/item; corrections are reflected; deleted records disappear; 500 synthetic receipts remain practical to browse/search; original evidence is reachable from results.
- Tests: Search create/edit/delete consistency, merchant/raw/normalized/SKU coverage, supported multilingual examples, restart and a 500-receipt performance/usability sample.
- Risk/notes: No semantic search, AI chat, cloud backend or mandatory multiple wallets. Camera testing is the next phase after the simulator demo, not part of this task.
- Chat: 01a117d0-ee31-7363-9ee0-f0b9986d83f2 (local; implementation verified, handoff ready); archived 2026-10-09

- Verification evidence: 83 hosted unit passes, one hardware-only skip and seven native cases passed; final large-text spacing and retained-return follow-up are scoped in the manifest. The 500-fictional-receipt sample covers browsing, Unicode, filters and source access. Release signature/Debug-control exclusion verified; normal encrypted wallet unchanged. [Contract and complete demo review](docs/SEARCH.md), exact results and source scope. Main-chat independent review and normal Release restoration passed; all twelve encrypted receipts/originals/preferences are unchanged. Planned milestone commit: `feat: add local purchase history and receipt search`.

- Search detail follow-up (2026-10-08): direct history reader replaces wallet-lift entry from search; paper fades upward 12 points and match context shares scrolling instead of a fixed occluding inset. Five affected native cases passed with final sources, including long-paper/header scroll, large text/source/provenance, edit/archive/delete/restart and home-wallet return. Verified Release installed; twelve encrypted receipts/originals/preferences unchanged. Exact scope. Physical-camera phase remains unapproved.

- Phone-layout follow-up (2026-10-08): removed review's clipped blank spacer, raised native glass controls, restored contrasting on-switch tracks, fixed the long-reader viewport/footer/action inset and return coordinates, and added slower bidirectional wallet follow-through. Eleven unique native cases passed across scoped iPhone 15 Pro Simulator runs; six final-source cases cover the completed reader fix. Optimized Simulator and compilation-only physical iOS SDK builds passed, and normal encrypted wallet data is unchanged. Local Personal Team configuration is preserved. Exact results and screenshots. User phone reload/review pending; planned commit: `fix: correct receipt insets and soften wallet motion`.

## T08 — Guided receipt camera

- Status: implemented and verified in Simulator; physical camera review pending.
- Dependencies: T05 receipt import/review/storage and T07 demo refinement.
- Scope: Camera import choice, native rear-camera capture, modern guide and glass controls, explicit Retake/Use photo, local recognition handoff, cancellation and permission/unavailable/error paths. Preserve original images and existing storage/signing identity.
- Acceptance: capture leads to existing editable review only after Use photo; unaccepted photos never save; Simulator has a clear alternative; normal buttons share the app's sizing/style.
- Validation: six unique UI checks passed, with the three affected capture/layout cases rerun after final refinements; Simulator and unsigned physical SDK Release builds passed. Evidence. Actual camera permission, orientation, focus and sharpness are physical-iPhone checks.
- Next task: user review and guided physical camera test, awaiting approval. [Camera test steps](docs/CAMERA.md).

## T08 privacy and receipt-status follow-up · 2026-10-09

Previous task: guided camera capture (`8cd0246`). Current milestone: usable demo polish and device preparation. Completed receipts now use a corner checkmark in previews and wallet/history detail; routine review/saved labels are removed while incomplete warnings remain. Optional Face ID app lock defaults to a five-minute return delay, uses passcode fallback, gates store opening, requires fresh authentication at launch, and verifies changes that weaken protection. Existing encrypted receipt storage remains unchanged.

Ten lock/lifecycle unit checks and eight final native UI checks passed, including cancellation, retry, immediate return, grace return, settings, wallet/history checkmarks, repeated home transitions and long-paper bottom clearance. Simulator and unsigned physical SDK Release builds passed. The recurring alert came from a disposable XCTest runner missing its test launch environment; it was uninstalled and command-line UI tests now clean it up on exit. [Implementation and iPhone checks](docs/APP_LOCK.md), validation.

Next task: guided physical iPhone test of Face ID/passcode and camera capture, awaiting user approval.

## T08 screen-bottom cover follow-up · 2026-10-09

Previous task: app lock and receipt checkmarks (`ea03a41`). Current milestone: demo visual refinement. The wallet’s upward motion lifted the fixed-size pocket backing off the bottom safe area, exposing receipt paper below the controls. The backing now grows by the upward travel so its top follows the wallet while its bottom keeps covering the screen. Existing feathering, wallet motion and control positions remain intact.

The old source reproduced the issue during partial scrolling. Two native cases passed after the fix: bottom pixel coverage through both scroll directions with a tappable import control, and repeated receipt detail/return layering and position checks. Both Simulator and unsigned physical SDK Release builds passed. Before/after and validation. Next task remains the guided physical iPhone camera and Face ID check, awaiting approval.

## Phase 2 — Personal on-device accuracy release

Created at the user's request on 2026-10-09. P2-01 through P2-03 were separately approved and accepted; P2-04 and P2-05 were separately approved and their implementations are independently accepted. Physical-phone release checks remain pending. Creation alone is not approval to begin implementation. Run P2-01 through P2-05 sequentially, accepting dependencies and requesting the next approval in Main. Later scopes can be refined using the audit, without starting them early.

Common constraints: entirely on-device recognition and evaluation; personal testing on the China-market iPhone 15 Pro without an Apple Intelligence requirement; no cloud uploads or TestFlight. Preserve originals, installed data, stable app/storage identifiers and local Personal Team signing settings. Keep raw receipt images, OCR and labels out of Git. Main owns user questions, independent review and signed commits/push.

## P2-01 · Recognition failure audit

- Status: complete and accepted after independent main-chat review (2026-10-09); ready for signed milestone commit.
- Dependencies: none; user explicitly approved P2-01 in Main on 2026-10-09
- Goal: Separate capture, text recognition, layout association and interpretation failures using reproducible checked references.
- Scope: Start with the existing five references and available problematic phone photos. Specify a private corpus expansion toward 30 purchases, grouped by purchase and split into development/held-out sets. Measure per-store fields, exact item amounts, omissions/extras and latency/correction effort where actual phone measurements are available.
- Acceptance: A private reproducible baseline, aggregate failure report with denominators and limitations, and a ranked experiment plan. Unmeasured phone metrics remain explicitly pending. No production recognition change in this audit.
- Validation: Reproduce checked evaluation results, validate scoring and receipt-level set separation; synthetic scorer checks for missing/extra lines.
- Acceptance evidence: Unchanged production Swift recognition/parser compiled in an isolated local Mac worker. Historical, frozen Swift and fresh Vision/Swift runs all recover 57/66 exact purchase amounts, 2/5 totals and zero reconciled receipts. Five successful repeat pairs agree. Per-store counts, private failure-index evidence, conservative stage suspects, 30-purchase expansion/split plan and explicit unmeasured phone metrics are documented in recognition audit. Twelve new checks and 14 existing evaluation tests pass; independent rescoring/hash/purchase-separation verification passes. All five existing purchases remain development only; held-out set is empty. No production behavior, originals, installed receipts or signing settings changed. Main independently reproduced the archived/current scores, passed the 12 new checks and 14 unchanged historical checks, verified final evidence/source hashes and confirmed 46 existing app/test files plus the signing diff unchanged. P2-02 remains unstarted. See Main review.
- Chat: 01a11f0a-0bc6-7490-90fc-8b250e2c593f (local; complete and independently accepted)

## P2-02 · Capture and document layout

- Status: complete and independently accepted in Main on 2026-10-09; no production candidate promoted.
- Dependencies: P2-01 independently accepted/pushed (`52fff21`); separate P2-02 approval received.
- Goal: Improve capture and document structure only where measurements show a benefit.
- Scope: Use the audit to choose image quality/crop/perspective experiments and compare accurate text OCR with Vision document recognition. Retain original photos/orientation and map processed coordinates back to original evidence. Preserve long and mixed-language receipts.
- Acceptance: Before/after scoring on identical inputs, correct source highlights, a conservative fallback and latency results. Promote improvements only when correction burden improves without material retailer regressions.
- Validation: Target identified failures, image orientation/source mapping, long-receipt retention, fallback and relevant actual-device checks.
- Result: Six variants × five checked development images × two passes. Baseline 57/66 exact purchases; document paths 45–46/66. Price association retained 57/66 but regressed No Frills extra-line/correction proxies. No candidate promoted; production remains unchanged. 14 layout checks, 12 audit checks and 14 historical checks passed; Mac worker/iOS SDK typecheck, 16 fictional orientation requests, full parser repeats and read-only capture verification passed. Native tables actually applied 69 rows on three images; two had no tables. Phone latency, unseen validation, human correction seconds and mixed-language OCR quality remain unmeasured. Results/handoff.
- Chat: 01a11f0a-a799-7613-a539-649aea09f8dc (local; complete and independently accepted)

## P2-03 · Retailer parsing accuracy

- Status: complete and independently accepted in Main on 2026-10-09; limited interpretation improvement, release accuracy target remains unmet.
- Dependencies: P2-01 and P2-02 accepted; separate approval
- Goal: Improve interpretation of No Frills, Costco and T&T receipt layouts.
- Scope: Implement evidence-driven item/amount pairing, wrapped lines, quantity/weight, discounts, taxes/deposits and total rules with a conservative generic fallback. Keep ambiguity visible. Money arithmetic stays deterministic.
- Acceptance: Per-store development and held-out comparisons, omissions/extras and no unacceptable regressions. Never tune rules using held-out labels; matching totals alone do not establish correctness.
- Validation: 60 native unit passes (22 new parser cases), 48 evaluator checks, before/after frozen replay and ten fresh local Vision requests, read-only preservation/provenance verification, unsigned iOS Release SDK build. Five exposed development purchases only; zero held-out purchases. No receipt-ID rules or label edits. Main independently checked final sources and counters; release/generalization/phone timing remain unverified.
- Evidence: merchant/date 3/5→5/5, totals 2/5→3/5, correction proxy 20→14, purchases unchanged 57/66, all-line amounts unchanged 61/73, omissions 12, extras 1→0; no measured store accuracy regression. Report.
- Chat: 01a11f0a-b32c-79e2-935a-f827fdb443f8 (local; complete and independently accepted)

## P2-04 · Faster receipt corrections

- Status: implementation independently accepted by Main (2026-10-09); timed physical-phone acceptance and accuracy/time goals remain pending.
- Dependencies: P2-03 accepted; separate approval
- Goal: Reduce the time and edits needed to finish a receipt.
- Scope: Design compact issue-first review, easier original-image comparison and focused edits/retries. Preserve paper/Liquid Glass styling, accessibility, stable wallet transitions, provenance, Save draft and explicit review/reconciliation before Finish.
- Acceptance: Timed phone walkthroughs for normal, long and deliberately difficult receipts demonstrate less correction effort. Distinguish measured results from remaining user checks.
- Validation: 48 unique unit passes; final two scoped native methods pass, broader four-pass/one-timeout result retained; unsigned iPhone SDK Release passes. Focused corrections, source/draft/split gates, field routing, long return and structural large-text checks verified. Phone timings/shortcuts remain pending; no new OCR retry replacement feature.
- Report: Focused correction behavior, verification and phone walkthrough; Main acceptance. Milestone commit message: `feat: add focused receipt corrections`. P2-05 was subsequently separately approved and accepted.
- Chat: 01a11f0a-ba3e-7900-8104-a84e50f4758e (local; approved P2-04 implementation)

## P2-05 · Personal v0.2 release readiness

- Status: implementation independently accepted by Main; physical-phone release checks pending.
- Dependencies: P2-04 implementation accepted (`50e1fb0`); separate P2-05 approval received. Phone correction/accuracy measurements remain release checks.
- Goal: Make the personal v0.2 build restorable and repeatably testable.
- Scope: Add portable encrypted export/restore for receipts, originals, revisions and related data, independent of the device-bound storage key. Validate files transactionally in an isolated store; copying SQLite alone is insufficient. Prepare upgrade/offline/lifecycle and shopping-session checks.
- Acceptance: Successful isolated restore with evidence/revision preservation, safe cancellation/error handling, upgrade data preservation and recorded phone release checks. Accuracy/correction targets must be measured or reported unmet; no TestFlight/cloud.
- Validation: Export/restore integrity and failure cases, upgrade preservation, offline import/camera, Face ID/passcode, interruptions, long originals, search and exact split verification.
- Evidence: Personal backup/release protocol, bounded verification and source hashes. Portable password protection, merge-only preview/confirmation, originals/revisions/review/splits preservation and isolated upgrade are implemented. Main owns acceptance, signing and commit/push. No phone or normal-Simulator installation.
- Chat: 01a11f0a-c1bc-7f10-a798-f1160a895919 (local; approved P2-05 implementation)

P2-05 Main acceptance: password-only decryption verified independently with 12 checks; 55 source and 10 fictional screenshot hashes match. Final native Files save/cancel paths pass, isolated upgrade evidence retains all three fictional receipts, and unsigned v0.2/build 2 compiles. Private data, the normal Simulator wallet and local signing changes are preserved. Main review. Commit message: `feat: add portable encrypted receipt backups`. Next: guided personal v0.2 iPhone walkthrough, awaiting user approval.

## Personal v0.2 iPhone walkthrough · 2026-10-11

- Status: user approved in Main; preparation and physical checks in progress.
- Dependency: P2-05 accepted and pushed as `e419d15`.
- Scope: existing iPhone 15 Pro in-place update, retained-wallet check, password backup/duplicate preview, offline capture and timed focused corrections. No uninstall/reset or new feature phase.
- Guide: One-step-at-a-time phone walkthrough. User observations, real accuracy, correction time and lifecycle outcomes remain pending; do not mark this task complete from a build/install alone.

## Phase 6 — Verified recovery and correction effort

Planning and revision approved on 2026-10-17; full agenda saved. No implementation started. Task order: P6-01 diagnose the two failed totals; P6-02 prove automatic total recovery in isolation; P6-03 integrate the proven total fix; P6-04 diagnose/prove item recovery; P6-05 integrate the proven item fix; P6-06 optional focused-correction trial; P6-07 final evaluation or early decision report. P6-02 must demonstrate at least one total recovery with no loss of checked successes before the normal sequence continues. A failed proof stops implementation rather than diverting into polish. P6-01 is approved and complete as a read-only two-total diagnosis. P6-02 was approved and completed: 20 crop reads, zero total recoveries, gate failed. Report and stop decision. P6-03 and the normal sequence are stopped. P6-02B is complete: totals remain 3/5, zero recoveries, gate failed. Report. P6-07 decision report completed; Phase 6 closed with accuracy goal unmet. No P6-02C or integration authorized. No new-model work or device update is authorized by planning approval.


## P6-07 early phase decision — complete · 2026-10-18

Decision report: Phase 6 accuracy goal unmet; no production change. P6-03–P6-06 not executed. Proposed P7-01 isolated offline OCR comparison is unstarted and awaits separate approval; no automatic P6-02C or integration.


## P7-01 — deployment gate failed · 2026-10-18

Approved independent OCR comparison stopped before inference: pinned OpenCV 4.3.0 is incompatible with arm64 Simulator. No accuracy result. Report. Proposed P7-01A isolated same-version OpenCV source build and resumed benchmark requires separate approval. No production change or device update.


## P7-01A — completed · 2026-10-18

Approved repair kept OpenCV 4.3.0 and PP-OCRv5_mobile fixed. Deployment passed; private comparison complete; accuracy gate failed. Results. No production integration. P7-02 one-item interpretation proof proposed only, pending approval.
