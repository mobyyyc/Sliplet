# Progress

> Historical evaluation tools, phase reports, and screenshots are available in Git at revision `e3c90e1`.

## Phase 43 · Everyday Refinement

Storage selection now uses the shared glass capsule and action bar. The confirmation explains 30-day retention and delayed storage recovery. Reviewed before/after Simulator screenshots and passed the storage UI test for no selection, one and two receipts, cancellation, deletion and opening the remaining receipt.

Wallet paging follow-up. The indicator and selection feedback now follow the visible midpoint during dragging and settling. A three percentage point return margin prevents chatter. Three Simulator tests cover the boundary, release, cancellation, interruption, reversal, edge resistance and Reduce Motion. Physical haptic timing remains unverified.

[Implementation and verification](docs/PHASE43_EVERYDAY_REFINEMENT.md). Added a single cold-launch paper rise, revised release motion and tested two populated wallets. Added contextual undo, keyboard traversal, accessible amount layouts, camera interruption handling and English, Simplified Chinese and Traditional Chinese resources. Reused sorted search results for the wallet and exercised up to 10,000 fictional records.

27 targeted unit tests and 23 distinct UI tests passed across Simulator runs. Unsigned Release build passed. Physical frame pacing, haptics, camera hardware and human language review remain separate checks.

## Phase 42 · Premium Polish

[Seven work areas and store draft](docs/PHASE42_PREMIUM_POLISH.md). Simplified settings, shared glyphs and loading states, original retry, adaptive first launch, solid wallet controls under high contrast and less work per swipe. The Release manifest includes app-only preferences.

Across targeted Simulator runs, 12 unit and 10 distinct UI checks passed. Covered elastic scroll, pan reversal, preference persistence, settings, search recovery, original return, sample save and high-contrast small-screen controls. The empty-wallet contrast test now waits for the fictional wallet to finish resetting. The first capture button measured 21:1 in dark and light. Device feedback, sustained performance, failure injection and submission are pending.

## Phase 41 · Refund deletion

Fixed a linked import conflict after permanent refund deletion. Manual return status and notes survive. Undoing a move to Recently Deleted preserves the original link. The development container still needs an eligible team.

## Phase 41 · Sync follow-up

[Offline recovery and restart checks](docs/PHASE41_DATA_SAFETY.md#follow-up-after-phase-40) passed, including item warranties and linked refunds. 110 tests passed, one physical-device check skipped. The default signed build succeeded. Development CloudKit provisioning failed on Personal Team. No live sync, installation or cloud upload.

## Phase 40 · Proof of purchase

[P40-02 through P40-10](docs/PHASE40_PROOF.md) add original and paginated PDF sharing, single-copy redaction, combined PDF beside ZIP, and item warranties, return status, linked refunds and optional reminders. The existing Wallets deadlines route includes upcoming item dates. Encrypted recovery preserves records with reminders off. 50 unit tests, seven distinct simulator UI tests and an unsigned iPhone Release build passed. No device installation or physical notification test.

## P40-01 · Sharing and original receipt entry points

[Audit and decisions](docs/PHASE40_PROOF.md). Original now shares image, PDF and printed-text controls across detail, search and history. Digital receipt identifies the rendered PNG preview. Both reimbursement routes use Export ZIP. 11 unit tests and six simulator UI tests passed with fictional records, covering original PDF, history and search return, system share preview, tag and selection ZIP exports. No device test.

## Phase 39 · Faster capture and review

[P39-01 through P39-08](docs/PHASE39_CAPTURE.md) implemented. One authenticated control and shortcut open the camera. Optional continuous capture, a linked original beside the keyboard and Next draft preserve the existing review steps. 73 unit tests, 13 distinct UI tests and unsigned iPhone Release build passed. System invocation and camera hardware pending device verification.

## P38-11 · Acceptance and repeat use

[Acceptance report](docs/P38_11_ACCEPTANCE.md). 134 selected unit tests and 12 distinct UI tests passed across simulator runs, including both SE reading checks after removing the decorative printer on short layouts at accessibility text sizes. Four taps to save a draft and one to open an original from search. Each range found 11 of 12 known positive pairs with no false suggestions across five negatives. No device, spoken VoiceOver, volunteer or retention claims.

## P38-10 · Backup and cross-device continuity

Versioned membership, pair exclusions and undo provenance now round-trip through encrypted backup. Added scoped purchase decisions to the DEBUG offline replica, with transaction checks for stale replay, concurrent changes, invalid memberships and retired receipts. Live iCloud remains off.

70 selected simulator tests passed across backup, recovery, purchase links and offline replicas. No live account, physical device or large-volume run. P38-11 awaits approval.

## P38-09 · History and compact summaries

History includes confirmed group members across stores, keeps suggestions out of counts and shows recent verified price pairs. Manual search and correction work independently of AI. Original receipt links remain available.

44 unit and six History UI tests passed on simulator with fictional records. Covered all group entry points, revisions, exclusions, distinct receipts, mixed prices, original navigation, search and accessibility text sizes. No phone or live sync test. P38-10 awaits approval.

## P38-08 · Review groups and undo

Review direct matches, separate variants and explicitly choose Same product or Different products. Save selected decisions together with revision-bound evidence. Undo the last review in this session. No price inference or automatic approval.

37 unit tests and the History → review → apply → undo UI test on simulator with fictional records. Coverage includes rollback, exclusions, deleted and revised receipts, and refusal to overwrite later decisions. No phone or cloud test. P38-09 awaits approval.

## P38-07 · Candidate matching and privacy

[Local matching and optional checks](docs/PHASE38_RECEIPTS.md#p38-07--candidate-matching-and-privacy). On 17 fictional pairs local discovery found 11/12 positives and flagged 0/5 negatives. The standalone Apple probe found 8/12 and flagged 3/5. Run only on request. Validate batch references, recheck the destination, and keep results in the preview. No automatic uploads or merges.

58 unit tests and two UI flows passed on simulator. Separate opt-in Apple probe. No live cloud requests, real receipts or phone tests. P38-08 awaits approval.

## P38-06 · Organize purchases preview

Purchase overview and sparse History now open the same local scope preview. Default to all saved receipts and the past month. Display exact dates, receipt and item counts, exclusions and local processing. Undated inclusion is explicit and resets on scope change. No AI, upload or link changes in this step.

19 overview tests and 3 UI tests passed on simulator with fictional records. Checked local calendar boundaries, evidence, copy handling, scope, navigation, undated inclusion and maximum text layout. No physical device test. P38-07 awaits approval.

## P38-05 · History discovery baseline

[17 fictional pairs and failure analysis](docs/PHASE38_RECEIPTS.md#p38-05--diagnose-missing-history-entries). Discovery surfaced 4 of 12 same products and 1 of 5 distinct products. All 12 approved pairs resolved both ways after explicit simulated decisions. No production behavior changed. Simulator ran 12 purchase link and 6 price tests, 17 passed and the private price test skipped for absent validated input. P38-06 awaits approval.

## P38-04 · Find and show the original

The search result original button opens the existing evidence viewer with matched line IDs, without opening detail or replacing import state. Multi-select hides it. Capture date (undated) filters missing purchase dates by Sliplet extraction time, without changing purchase fields or wallet rules.

17 browsing and wallet rule tests and 3 distinct simulator UI tests passed across targeted runs. Tested undated filtering, the original and detail return paths in 500 fictional receipts with a merchant filter and Unicode query, and large text with reduced motion. Long merchant names can truncate at accessibility sizes. No device or direct PDF preview test. P38-05 awaits approval.

## P38-03 · First use and save feedback

One empty-wallet hint covers scan, Photos and Files. The detail title confirms a committed draft or finished receipt for 2.5 seconds. Leaving detail or covering private content clears it. Both commits share the existing soft haptic. The paper lift uses a shorter ease-out for new saves unless Reduce Motion is active. No capture or review steps changed.

39 workflow and 5 UI tests passed on simulator across targeted runs. Covered interruption, queued capture, first draft, large type, reduced motion and finishing a reopened draft. A 19 pt return-position mismatch passed the original tolerance after retaining the wallet inset during draft editing. Some runs emitted a simctl diagnostics warning after tests. Physical haptics and first-use comprehension remain unverified. P38-04 awaits approval.

## P38-02 · One place for unfinished work

To review shows a count across wallets and filters. One item resumes directly, multiple items open a list distinguishing paused imports, waiting photos and saved drafts. The camera stays centered at 64 pt. Import and discard behavior unchanged.

39 workflow tests and 6 UI tests passed on simulator with fictional data, including mixed states, full queue and large type. One fixture timed out opening the photo and passed on rerun. A simctl diagnostics warning appeared after tests. No physical device validation. P38-03 awaits approval.

## P38-01 · Baseline and import regression checks

[Simulator audit](docs/P38_01_BASELINE.md). 11 UI tests passed including the new first draft and repeated shutter path. No app behavior changes. Human comprehension and physical camera timing remain unmeasured. P38-02 awaits approval.

## Phase 38 · Product direction

[Everyday receipts and product history](docs/PHASE38_RECEIPTS.md) preserves current import, simplifies unfinished work and adds a planned opt-in AI grouping and offline continuity track.

## P41-07 · Simulator acceptance

[Results and live gates](docs/PHASE41_DATA_SAFETY.md#p41-07--acceptance-and-rollout). 103 unit tests and 3 fresh-simulator UI tests passed, one hardware-only check skipped. Verified 256 originals on two replicas, 32 edits, scope isolation and independent recovery after peer deletion. Encrypted test assets now stay on disk between reads. No changes to the shipping app. Cloud sync remains disabled. Phase 38 planning awaits approval.

## P41-06 · Offline conflicts, deletion and linked records

iPhone 15 Pro Simulator passed 8 replica, 2 recovery and 36 backup tests. Covered divergent histories, retirement before replay, late editing, pause across restart, independent archive recovery and transactional linked data. [Offline scope and remaining gates](docs/PHASE41_DATA_SAFETY.md#p41-06--conflicts-deletion-and-linked-data). No live account or device use. P41-07 pending approval.

## P41-05 · Incremental replay, offline prototype

Two disposable stores with separate keys exercised initial merge, offline edits, stale acknowledgments, close/reopen, rollback, duplicate delivery, corruption, simulated quota and storage failures, a padded 16 MiB image and conflicting revisions. iPhone 15 Pro Simulator passed 4 replay, 2 recovery and 36 backup tests. No live transport, device install or production enrollment. [Limitations](docs/PHASE41_DATA_SAFETY.md#p41-05--incremental-sync-with-offline-replay). P41-06 pending approval.

## P41-04 · Private sync feasibility

[Recovery decision](docs/P41_04_PRIVATE_SYNC.md). Fresh-reader decryption and rejection checks passed with fictional data in memory. iPhone 15 Pro Simulator passed 2 recovery and 36 backup tests. No app or entitlement changes. Live sync stays blocked pending provisioning, review and full enrollment drill. P41-05 may proceed offline after approval.

## P41-03A · Storage management

Settings → Storage measures local data and device free space. Largest Receipts supports opening a receipt and moving a confirmed batch to Recently Deleted. Cleanup is limited to inactive, marked staging directories from earlier sessions. Changed files are skipped and usage is measured again.

Simulator results with fictional data: 82 unit tests passed and one hardware protection test skipped. Coverage includes a >256 MiB library, empty storage, duplicate inbox submissions, batch rollback, active and changed staging folders, cancellation and symlinks. A UI test passed selection, cancellation, moving two receipts and opening the remaining receipt. Reviewed the dark-mode overview. Unsigned Release build passed. Zero free space was simulated in the breakdown test. No physical device or real disk exhaustion test.

## P41-03 · Recently Deleted

Settings → Recently Deleted restores the original, history, split, linked refunds, surviving wallet overrides and return dates for 30 days. Notifications stay off. New archives omit trashed records. Prior backups cannot silently revive an ID in the bin. Separate permanent deletion, expiry cleanup and whole-library purge remove local originals.

Simulator checks with fictional data: 131 targeted unit tests passed, one physical file-protection test skipped. Coverage includes exact expiry, stale deletion tokens, rollback, reopen, backup replay and asset removal. A UI workflow passed deletion, permanent deletion cancellation and restoration from 2 to 3 saved receipts. Unsigned Release build passed. Xcode reported a simulator diagnostics collection issue after tests. No physical device installation or testing.

## P41-02 · Backup history and verification

Settings → Encrypted backups shows the last confirmed Files export, changes since that snapshot and verification time for the same archive. Export lists pending work outside the archive. Verify backup uses the full isolated staging path without offering a merge. No archive format change or password retention.

33 simulator backup tests passed, including before-save changes, relaunch, cancellation, foreign archives, wrong passwords and the existing >256 MiB test. Four UI checks passed across runs for verification without restore, cancellation, password cleanup on background and a local Files save with last export and duplicate preview. The picker test excludes the underlying wallet heading when locating the Sliplet folder. Unsigned Release build passed. No physical iPhone or remote storage provider tested.

## P41-01 · Recovery audit

[Coverage and drill results](docs/P41_01_RECOVERY.md). All 31 ReceiptBackupTests passed in Simulator with fictional data, including three new drills. Mixed restore preserved both receipts and their originals. Replay added no duplicates and a prior snapshot did not overwrite a correction. Injected ENOSPC and cancellation rolled back on an occupied store. Pending intake and waiting photos are outside the archive. No runtime or schema changes. Physical storage pressure and device migration remain untested.

## Phase 41 · Data safety and sync planning

[Phase 41](docs/PHASE41_DATA_SAFETY.md) takes priority over Phase 38. Start with a fictional cross-key recovery drill. Storage measurement and safe cleanup follow Recently Deleted, before cloud work. Keep cloud sync off pending a separate recovery design and validation. No runtime changes.

## Phase 37 · Camera-first capture

[Camera-first capture](docs/PHASE37_CAMERA.md) is complete for Simulator. Wallet + opens the camera directly. Photos and Files share the shutter surface. Cancellation preserves quick mode, which applies only to new shutter captures. Paused imports retain separate review and replacement actions. Additional inputs queue without replacing work.

73 targeted unit tests and 17 distinct UI tests passed across runs using fictional fixtures. These covered camera fallback, rotation layout, large text, retake, quick capture, picker cancellation, backgrounding, single and multiple photos, scanned and text PDFs, paused work, full queue and navigation. Switching to the system file importer resolved dropped PDF selections. A specific accessibility identifier disambiguated the full queue action on rerun. The unsigned iOS Release build passed with the existing wallet and workspace warnings. Some simulator diagnostic collection failed after tests, but XCTest recorded the results.

No device installation. Live focus, physical rotation, permission prompt and cold/warm camera startup measurements are deferred at the owner's request.

## P36-06 · Cross-feature regression

On the iPhone 15 Pro simulator, 147 targeted unit tests passed across nine suites. Nine existing UI workflows passed, covering two-way paging, scroll restoration across rule wallets with 1,000 receipts, 500-receipt search and Unicode, search return, accessible settings, per-photo selection, backup cancellation and background password disposal, and annual navigation. The new test filters to February 2024, opens the annual archive, returns to the wallet and verifies one matching receipt in Search. Its first run matched two same-named buttons. Scoping the tap to the menu cell fixed the test and the isolated rerun passed. No production changes were needed.

Unsigned generic iOS Release build passed. Two actor-isolation warnings remain in ReceiptWalletScene.swift at line 1654 and an unused task result in ReceiptWorkspace.swift at line 1761. Xcode could not collect some simulator diagnostics via simctl, but XCTest recorded the results. No physical haptics, frame timing or live provider calls were tested.

## P36-05 · Encrypted backup and restore

The busy form shows per-operation stages with byte counts during copying and receipt counts during encryption, validation and restore. File selection refreshes metadata on retry and checks the header before copying the rest in bounded chunks. Errors give recovery guidance. Archive format, encryption, preview confirmation and limits are unchanged.

28 backup tests and two UI workflows passed in the iPhone 15 Pro simulator. A fictional archive above 256 MiB restored all 16 originals with matching digests. Tests also covered same-path file replacement, cancellation, rollback, simulated storage errors, Files cancellation and merge through relaunch. No physical device or actual full disk was tested.

## P36-04 · Wallet scope in purchase and annual overviews

Both views identify the wallet and indicate active filters. The overview index follows the displayed papers, including membership and filter changes. Annual month navigation only focuses a visible receipt. Review, duplicate and currency rules are unchanged.

29 simulator unit tests and two fictional UI workflows passed. Coverage includes filtered Favorites with same-month purchases outside the wallet, excluded archives, year switching, empty months, wallet return and merchant detail restoration. No physical-device verification.

## P36-03 · Search responsiveness

Typed edits now match and group an immutable in-memory snapshot off the main actor. A later edit, filter change, data refresh or dismissal cancels pending publication. Rows and highlights share the same completed query. Merchant terms and script matching are reused during scans.

On the iPhone 15 Pro simulator with fictional data, 500 encrypted records and 50 six-query batches gave median 74.74 → 38.33 ms per batch. For 1,000 records and 60 synchronous filtered updates, p95 was 21.50 → 11.89 ms. These measure computation, not key-to-display or physical-device latency. 35 unit tests and five UI tests passed, including rapid replacement, clearing, suspension, Unicode, large text, archive recovery, keyboard dismissal and navigation.

## P36-02 · Settings and AI availability

Settings summarizes providers available in the photo menu. Each provider keeps its own connection state. New photos start locally and the retired reader preference is removed. Settings inherit Dynamic Type with centered values and stacked large text. Simulator checks passed for 24 connection tests and eight UI cases. Rechecked three layout cases and inspected standard and accessibility screenshots after adjustments. No live API or phone testing.

## P36-01 · Interruptible wallet paging

A new horizontal pan can take over the displayed track while it settles. Release easing uses velocity and remaining travel. The visible wallet indicator remains the selection feedback trigger. Two focused tests covered immediate chaining, reversal, cancellation, edge resistance, reduced motion and privacy interruption. Two iPhone 15 Pro simulator UI tests passed for bidirectional paging and restoring scroll position with 1,000 fictional receipts. Hardware feedback and physical frame pacing remain unverified.

## Wallet paging · Selection feedback

The page dots and selection haptic now track the same displayed wallet. The 1,000-receipt simulator round trip preserved scroll position. Physical timing remains unverified.

## AI recognition settings · Provider menu

A single Provider menu replaces the segmented control and default row. Status text uses body type. All three settings UI tests passed on simulator.

## AI recognition settings · Provider picker and Model row

Removed the extra provider frame, separated Connect from the rounded Model group, and added monochrome Gemini, OpenAI and Claude marks. Verified provider switching, model identity at large text sizes and custom setup with simulator fixtures. No live API requests.

## P35-34 · Complete

[Local candidate selection](docs/PHASE35_RECOGNITION.md#p35-34--local-candidate-selection) added original-image previews for date and summary choices. On 24 exposed photos AFM gained one merchant but lost two dates. Fill-only protected the dates and still introduced a wrong merchant. Totals and subtotals did not improve. Simulator median rose from 963 to 1603 ms. The resolver remains evaluation-only.

## P35-33 · Complete

[Settlement and tax evidence](docs/PHASE35_RECOGNITION.md#p35-33--settlement-and-tax-evidence) improved subtotals from 13 to 17 of 21 and tax matches from 8 to 14 of 20. Totals stayed at 17/24. Neither wrong total was flagged. Five currency codes were explicit, six suggested and 13 unresolved. Simulator median was 990 ms versus 988 ms. Payments have no independent reference labels.

## P35-32 · Complete

[Purchase links](docs/PHASE35_RECOGNITION.md#p35-32--purchase-links) improved exact pairs from 88 to 102 of 154 on 24 exposed photos. F1 rose from 62.0% to 65.2% while precision fell from 67.7% to 64.2%. Quantity hits rose from 3 to 10 of 37 and discount ownership from 0 to 3 of 5. Simulator median rose from 946 to 972 ms. Source replay verified 24/24.

## P35-31 · Complete

[Source replay](docs/PHASE35_RECOGNITION.md#p35-31--source-replay) verified 24/24 native first passes in a separate simulator run without OCR. All 3,402 tokens linked. Both runs matched 88/154 item pairs and 14/24 totals. Geometry now uses a shared pixel-independent projection. Recognition policy is unchanged.

## P35-31d · Price candidates

The simulator audit identifies price spans inside tokens and counts rows with multiple amounts. A tested ownership helper leaves competing proposals unresolved. Eight focused tests passed. No production changes or private replay.

## P35-31c · Grouped rows

Grouped row spans link back to source tokens in parser order. Six focused simulator tests passed, including repeated purchases and missing geometry. No private replay or production changes.

## P35-31b · Token provenance

Native simulator snapshots now retain exact source spans for whitespace-delimited tokens. Four focused tests passed. No production changes or private replay.

## P35-31a · Source observations

The simulator probe now validates native observation IDs and maps available boxes back to the original. Two synthetic tests passed. No private replay or production changes.

## P35-30 · Resolution comparison

[24-photo simulator comparison](docs/PHASE35_RECOGNITION.md#p35-30--resolution-comparison) found 88/154 strict item pairs on native first-pass pixels, 87 on PNG replay and 85 each with two and four tiles. Both tiled runs changed a total to an incorrect value and increased latency. Keep native inputs. No production change.

## P35-29 · Line controls

[Simulator results](docs/PHASE35_RECOGNITION.md#p35-29--line-controls) reproduced the 24-photo baseline twice. Among 105 price-anchored probes, automatic crops gained 3 pairs and lost 27. On four transcribed rows from one photo the parser matched 4, tight crops matched 2 and full-page recognition matched 3. Keep the production reader unchanged.

## P35-28 · Stage trace

[Two simulator replays](docs/PHASE35_RECOGNITION.md#p35-28--stage-trace) reproduced 87 exact item pairs and 14 correct totals. No input hit the replay size cap. Of 67 missed items, 34 had price evidence only and 22 had separated name and price evidence. No production change.

## Phase 35B · Revised plan after P35-27

[Prioritize error isolation](docs/PHASE35_RECOGNITION.md#decisions-after-p35-27).
The simulator reported a minimum height of 0.0 for the production text request
and 0.03125 for document recognition. No reader changes.

## P35-27 · Vision text and coordinates

[Paired simulator replay](docs/PHASE35_RECOGNITION.md#p35-27-vision-text-and-coordinates-only) found 9 exact items for the model versus 87 for the existing parser. Both matched 14 totals. Keep the existing reader.

## P35-27 · Upright photo retest

[Upright retest](docs/PHASE35_RECOGNITION.md#upright-original-photos-without-an-amount-example) yielded 8 numeric and 2 strict total matches on 24 photos. Keep the existing reader.

## P35-27 · Original photo only

[Direct extraction](docs/PHASE35_RECOGNITION.md#p35-27--original-photo-only) returned 23 structured responses on 24 development photos with zero exact totals. No production change.

## P35-26 · Vision document comparison

[24-photo simulator comparison](docs/PHASE35_RECOGNITION.md#p35-26--vision-document-comparison) retained text Vision. With matched languages it recovered 87 exact items and 14 totals at 808 ms mean. Document lines recovered 74 and 12 at 880 ms. Table hints lost one more total. No production change.

## Phase 35B · On-device receipt understanding

[Proposed P35-26 through P35-35](docs/PHASE35_RECOGNITION.md#phase-35b--on-device-receipt-understanding). Confirmed AFM 3 Core Advanced with 8192 tokens and synthetic text inference on iOS 27 Simulator. Prioritize this model. Receipt evaluation and phone adaptation remain pending.

## P35-25 · API connection check

[Connection checks](docs/PHASE35_RECOGNITION.md#p35-25--api-connection-check) accept completed image-request replies without grading transcription. No real receipts or live accounts used.

## P35-24 · Photo reader preferences and model discovery

[Reader settings](docs/PHASE35_RECOGNITION.md#p35-24--photo-reader-preferences-and-model-discovery) now separate the photo default, connection management and one-photo overrides. Receipt uploads remain explicit.

## P35-23 · Custom Chat Completions

[Custom API setup](docs/PHASE35_RECOGNITION.md#p35-23--custom-chat-completions) supports a user-selected HTTPS server and vision model. Changing the connection requires a new image check and consent.

## P35-22 · Cloud provider selection

[OpenAI and Claude](docs/PHASE35_RECOGNITION.md#p35-22--cloud-provider-selection) join Gemini in AI recognition settings with separate keys and explicit image approval. No live uploads during development.

## P35-21 · Tilted total pairing

[Paired Vision replay](docs/PHASE35_RECOGNITION.md#p35-21--tilted-total-pairing) improved exact totals from 13 to 14 of 24. All previous matches survived. Mean simulator time stayed at 853 ms. Enabled the bounded geometry fallback.

## P35-20 · Failed total audit

[Eleven diagnostic traces](docs/PHASE35_RECOGNITION.md#p35-20--failed-total-audit) cover every baseline failure. Wide crops on nine missing totals found four labels without prices, four missing labels and one competing set. Two wrong totals had matching payment evidence. Keep automatic tender substitution disabled.

## P35-19 · High-resolution total rereads

[Simulator comparison](docs/PHASE35_RECOGNITION.md#p35-19--high-resolution-total-rereads) found no total gains on 24 development photos. Extra reads added 90–254 ms on average. No production change.

## P35-18 · Total localization

[Paired total replay](docs/PHASE35_RECOGNITION.md#p35-18--total-localization) on 24 development photos left 13 correct, 2 wrong and 9 missing totals unchanged. Card disagreement flagged both errors and three correct totals. No default change.

## P35-17 · Vision scale and row alignment

[Eight simulator routes](docs/PHASE35_RECOGNITION.md#p35-17--vision-scale-and-row-alignment) completed on 24 development photos. Contrast increased exact item matches from 87 to 91 of 154 but lost one correct total. Prioritize total localization. No production changes.

## P35-16 · Apple Intelligence and Vision

[Paired replay](docs/PHASE35_RECOGNITION.md#p35-16--apple-intelligence-and-vision) on 24 development photos found no automatic gain from existing selections. Expanded item merging reduced exact hits from 87 to 79 and doubled mean time. No shipping changes.

## P35-15 · Hybrid OCR

[Nine simulator routes](docs/PHASE35_RECOGNITION.md#p35-15--decide-the-shipping-path) on 24 development photos. Selective full Tiny added one correct merchant and one date for 267 ms more on average. No hybrid improved items or totals. Keep Vision and test header-specific routing on fresh purchases before release.

## P35-14 · Item assembly

[Paired item replay](docs/PHASE35_RECOGNITION.md#p35-14--products-and-prices) improved exact matches by 14 for Vision and Small and 5 for Tiny. Keep Vision as default. P35-15 needs fresh purchases and separate device evidence.

## P35-13 · Printed totals and dates

[Paired rescoring](docs/PHASE35_RECOGNITION.md#p35-13--totals-and-dates) gained three dates and one total per reader on 24 development photos, all in the other finished group. Checked results were flat. Keep Vision as default. P35-14 addresses item pairing next.

## P35-12 · Paired simulator comparison

[Vision, Small and Tiny](docs/PHASE35_RECOGNITION.md#simulator-quality-comparison) completed all 24 photos each. Vision led item F1. Small gained one correct total, only in the other finished group. Keep Vision as default and prioritize P35-13. Device profiling and fresh-purchase validation remain open.

## P35-11 · PaddleOCR simulator prototype

Both PP-OCRv6 presets passed the four synthetic checks in the [isolated simulator target](experiments/paddle/README.md). The shipping app still uses Vision.

## Phase 35 · PaddleOCR feasibility and plan

The [offline comparison plan](docs/PHASE35_RECOGNITION.md#p35-11-through-p35-15--offline-ocr-comparison-plan) schedules an iOS prototype and a controlled Vision comparison before parser changes. No PaddleOCR models or runtime ship with Sliplet. Vision remains the shipping reader.

## P35-10 · On-device selection review

The local reader requests only a heading when no product pairs are available. Invalid choices no longer discard unrelated valid evidence. Simulator replay found unreliable automatic name selection, so users explicitly choose a suggested heading when correcting a missing merchant.

## Today and Settings refinement · 2026-11-18

Settings combines display options near the top and moves Wallet information to About at the bottom. Wallet/List share a local-date Today group using the existing section treatment. Native search cancellation resets home to newest and suppresses inherited content-transition animation. Twenty-two focused unit methods and three distinct fictional UI journeys passed across scoped runs. Device optical smoothness remains an owner check. Behavior, verification and screenshots.

## Shared Wallet/List controls · 2026-11-18

Owner-requested revision replaces month/view/collection toolbar controls with separate Settings and grouped Search/Filters. Both views share date, store, collection and currency-specific total filters. Display preference moves into Settings. Twenty focused unit methods passed and two fictional UI journeys verify navigation, filter reset, search return and native date controls. Production Release builds pass. Behavior and verification scope.

## P14-03 browsing and search verified in Simulator · 2026-11-17

Collections and filters now have clear native entry points, including during active search. Results lead with merchant/price; optional evidence lives in Match details. Navigation, date corrections and Wallet/List switching retain receipt identity and position. Verification found and repaired an empty-wallet deferred-layout crash, hidden search controls and a small menu hit area. Twelve distinct UI methods passed across the acceptance selection and targeted repairs; 18 final unit methods passed. Three native wallet samples remain close to P14-02 in clock/CPU usage. Physical-phone smoothness and human VoiceOver acceptance remain unmeasured. P14-04 purchase overview is next for approval. Audit, results and evidence.

## P14-02 receipt organization verified in Simulator · 2026-11-17

Wallet/List now uses a circular upper-right glass button. The continuous paper wallet has cached month sections and direct month/year navigation, including Date unavailable. Detail returns and Wallet-to-List anchors preserve browsing position. Deterministic separated geometry fixes the large-text return shift. Seven UI methods, 15 unit methods and 88 browser checks passed. Native 1,000-receipt snapshots mounted 15–16 papers; measured 30-receipt round-trip clock time differs by +0.3% and CPU by +3.3% from the baseline. Frame/hitch timing and physical-device acceptance remain unmeasured. P14-03 is next for approval. Implementation results.

## P14-01 design studies complete · 2026-11-17

Two interactive receipt-browsing studies cover 5, 50, 200 and 1,000 fictional receipts. Month sections with direct Wallet/List switching are recommended. Eighty-eight browser checks passed, including month jumps, search, return position and bounded rendering. Large browser collections mounted at most 13 receipt elements. The existing native 30-receipt open/return resource baseline passed with retained CPU/clock samples. P14-02 requires approval of the selected layout. Design recommendation and limits.

## P13-05 split refinement verified in Simulator · 2026-11-17

Finalized splits open a dedicated per-person amount summary with Copy, Share, View breakdown and Edit split. After batch item assignment, tax allocation is a separate step offering purchase shares, equal shares or chosen payers. Multiple tax charges require individual choices. Seven focused UI cases and 33 calculation and persistence cases passed across the Simulator runs. Physical-device verification of this refinement remains pending. Phase 13 owner checks.

## P13-04 complete in Simulator · 2026-11-15

Purchase comparison leads with both recorded unit prices and groups optional evidence per purchase. Split progress links to unassigned items and adjustments. The large-text layout keeps one bottom action and reserves list space for it. Five focused UI cases and 27 unit and persistence cases passed. P13-05 iPhone Walkthrough is next for approval. Phase 13 plan and owner checks.

## P13-03 complete in Simulator · 2026-11-14

Receipt sharing is in the toolbar across Wallet, Search and Purchase History. Review prioritizes required corrections, and region reread starts with its target and current value. Fit and Full width show the same export at different preview scales. Twelve distinct UI cases and three native cases passed across focused runs. The system share sheet saved a 48-line opaque PNG in local Files. P13-04 is next for approval. Phase 13 plan and owner checks.

## P13-02 complete in Simulator · 2026-11-14

Landscape photo preparation now uses a side control panel, Gemini setup lives in the reading choice, and recovery prioritizes retry or offline reading based on the failure. Twelve focused Simulator tests passed and three cases passed again after the final layout adjustment. The iPhone walkthrough remains pending. P13-03 is next for approval. Phase 13 plan and owner checks.

## P7-01A completed · 2026-10-18

Same-version OpenCV repair passed deployment; PP-OCRv5_mobile benchmark failed accuracy promotion. Fresh comparable full-image results: Vision 42/66 strict item pairs, Paddle 25/66; totals both 3/5, zero recoveries. Historical baseline remains 43/66; input/runtime differences are disclosed. No production change. Results and next decision. P7-02 one-item interpretation proof is proposed only, pending approval; no further model sweep/integration.

## P7-01 deployment stop · 2026-10-18

Pinned sample cannot link for arm64 iOS Simulator: OpenCV 4.3.0 supplies a physical-iOS arm64 slice and excludes Simulator arm64. Default x86_64 compilation passes but the installed destination rejects it. No fictional/private inference; accuracy remains untested. Report. P7-01A compatibility repair is proposed and unstarted pending approval. Production and phone unchanged.

## Phase 6 closed · 2026-10-18

P6-07 early decision assessment is complete. Automatic accuracy goal unmet: totals 3/5, strict item pairs 43/66, fully correct receipts 0/5. Both isolated total policies failed; no production change. P6-03 through P6-06 remain unexecuted. Decision and researched alternatives. Proposed next task: P7-01 isolated, offline, one-engine OCR benchmark; requires separate approval for public model/runtime downloads and local evaluation. No integration, phone update or new model experiment has started.

## Previous direction · 2026-10-18

Phase 5 P5-01 through P5-06 are approved and complete as bounded implementation/development-evaluation tasks. P5-05 connects uncertain evidence to focused corrections, preserves Apply/Cancel and independent full review, and passes 60 native, 18 scorer, three UI and two private hosted tests. Five existing drafts retain their fields and source memberships; automatic accuracy is unchanged. No held-out or human-assisted accuracy claim. P5-05 report. P5-06 passes 87 native, 18 scorer, three private hosted and five fictional UI methods. Strict pairs remain 43/66, totals 3/5 and fully correct receipts 0/5; 62 region rereads provide zero additional paired amount recoveries. The accuracy goal is not met. Phase 5 evaluation. Phase 6 planning is approved and documented in the Phase 6 plan. The revised Phase 6 agenda starts with the two failed totals: diagnosis, isolated proof, then conditional integration. Item proof/integration follow only after the first gate; correction UI is optional and secondary. P6-01 diagnosis is complete: one amount is absent from OCR and its checked export, the other has a spurious OCR sign corrected in the existing transcript. Diagnosis. P6-02 isolated experiment completed with zero recoveries: totals remain 3/5. Failed gate and next decision. No production changes; P6-03 and subsequent implementation are stopped. P6-02B completed with zero recoveries and a failed gate: totals remain 3/5. Report. No P6-02C or integration is authorized; early P6-07 decision report is now complete (see phase closure above). No phone or normal Simulator wallet update. Older entries below are historical.

## Historical direction · 2026-10-13

The user accepts Phase 3 based on their Simulator check and moves on; a Phase 3 phone update/walkthrough is no longer the next prerequisite. Phase 4 **P4-01 is approved and verified**, with primarily Simulator-based receipt-accuracy testing and a read-only planning subagent explicitly requested. Follow the Phase 4 proposal. P4-01 completed the actual Simulator import baseline and failure map. P4-02 through P4-06 remain unstarted and each needs separate approval. Existing five receipts are development data. Main remains the sole user coordination point, with on-device recognition and private evidence preserved. Historical phone-measurement limitations below remain limitations, not failed prerequisites or newly passed checks. P4-01: 10 successful imports, five stable repeat pairs and preserved draft round trips; parser purchase recovery 53/66, three currency-unresolved receipts, zero fully correct receipts and zero held-out purchases. Measured report. Production app source is unchanged.

## Historical milestone
Phase 3 — whole-app UX audit and native interaction repairs, authorized in Main on 2026-10-12. Current plan and verification. The following Phase 1/2 entries are historical; Phase 2 implementations are accepted and archived. Initial phone open/unlock/retained-original checks passed, while backup, fresh offline recognition and human correction timings remain pending.

## Historical milestones
M0 — environment, design and extraction validation: complete and accepted. M1 — store purchase records: complete and accepted. M2 — usable imported-image receipt demo: complete and accepted. M3 — exact splits and purchase search: demo implementation complete in Simulator; T06 and wallet transitions accepted, T07 independently verified with normal Release installed; user review pending.

## Completed
- Full source brief read and empty repository inspected.
- User selected iOS only, No Frills/Costco/T&T and wallet-inspired UI.
- User approved simulator-first, image-import development and task creation.
- Initial Apple documentation research completed; findings remain to be demonstrated locally.
- Xcode 27.0 found at /Applications/Xcode.app.
- Planning documents and seven task chats created, with acceptance criteria and dependencies.
- iOS 27.0 simulator runtime verified installed (build 24A434).
- Local Git repository initialized from the existing GitHub `main` history; original LICENSE preserved. `origin` points to `git@github.com:mobyyyc/Sliplet.git` and local `main` tracks `origin/main`.
- Repository commit identity matches the existing local GitHub profile repository; SSH commit signing remains enabled.
- T01: one native SwiftUI iPhone app and hosted XCTest target; Debug/Release simulator builds and actual launch passed.
- Simulator Foundation Models generated a 39-character synthetic response; Vision recognized expected text from a bundled fictional PNG. Three tests passed with no failures or skips. Commands/evidence: docs/FOUNDATION.md.
- T02: two interactive wallet concepts with a shared digital receipt layout; 124 focused browser checks passed. Main-chat review verified final wallet/detail/large-text/dark screenshots and source scope. Design preview and handoff.
- Paper lift selected, with restrained layer shadows and native Liquid Glass navigation/buttons for the future native interface.
- T03: isolated local extraction harness, five independently human-verified receipts (2 Costco, 2 No Frills, 1 T&T), six fictional image fixtures and a measured recognition decision. Main-chat review passed 14 regression tests, matched final source hashes and independently reproduced the public human-scored aggregate. Runtime and synthetic browser checks passed. Report, [ADR 002](docs/adr/002-receipt-recognition.md).
- T04: validated exact-money/evidence models, append-only corrections and transactional encrypted receipt/image storage with real Keychain and schema migrations. Main-chat review matched final source hashes, inspected the actual xcresult (27 passed, 0 failed, 1 hardware skip), verified simulator entitlements and the Release signature. Synthetic process relaunch, hot-journal recovery and complete deletion passed. [Storage report](docs/STORAGE.md), [ADR 003](docs/adr/003-local-receipt-storage.md).
- T05: native image import, local Vision/parser, editable review, drafts and exact finish gate, original-image zoom/linked text, encrypted save/reopen/edit/delete, scene privacy cover and protected-data lifecycle. Paper lift includes shadows and native Glass navigation/buttons; all receipts have month/store browsing. Main-chat review independently checked actual 43-pass/1-hardware-skip unit results, two native workflow passes before the final cosmetic button fix, and three final accessibility/interaction passes with matching source hashes, Release build/signature/Debug-control exclusion, and five private reference-assisted round-trip reports (two finished, three drafts). Synthetic native screenshots reviewed; 14 simulator contrast exceptions individually classified/measured, without device certification. Demo report.

## Historical task
T07 phone-layout follow-up — review no longer cuts content behind a clipped blank strip; native glass actions sit farther above the home indicator, dark switches have distinct on tracks, and long home receipts reserve the actual footer and action-bar inset. Wallet leather follows both scroll directions at lower speed. Eleven unique native cases passed across scoped iPhone 15 Pro Simulator runs, including six final-source cases after the reader viewport repair; optimized Simulator and compilation-only physical iOS SDK builds passed. Normal Release installed, with all twelve encrypted receipts/originals/preferences preserved. User reload and visual review on their iPhone remain. Exact scope and screenshots.

## Historical Phase 1 task status
T01–T06: complete and accepted, including the wallet-transition refinement through T07 approval. T07: implemented and verified; independent main-chat review complete; user review pending. Task IDs are recorded in TASKS.md.

## Historical Phase 1 blockers and pending inputs
- xcode-select points to standalone Command Line Tools; verified build commands use DEVELOPER_DIR to select full Xcode per shell/command.
- Simulator local Foundation Models availability and generation verified; physical-phone availability remains unverified until its later phase.
- Five private HEIC images and independently checked human labels are present, matched to original hashes and Git-ignored. No additional reference-label input is pending.
- Apple's OCRTool image-model path is unavailable in Simulator; the actual comparison ran on the Mac. The selected Vision route and manual review are suitable for the next simulator demo.
- No reference-label input is pending. T05 integrates protected-data lifecycle and explains excluded backup/no restore. Physical file-protection/lock enforcement and device VoiceOver remain later iPhone checks; one hardware XCTest is explicitly skipped in Simulator. Native contrast audit exceptions are documented with synthetic measurements; full material/device certification is unverified.

## Decisions
Native Swift/SwiftUI; Mac/simulator first; Paper lift with layer shadows and native Liquid Glass navigation/controls; one simplified digital receipt layout across stores; original evidence preserved; local processing/storage; deterministic money; Vision plus deterministic parsing with mandatory source correction and reconciliation. Storage uses system SQLite with authenticated encrypted receipt/image payloads and a non-sync Keychain key, with ordinary backup excluded. Local model variants remain evaluation-only; cloud and physical camera deferred.

## Historical Phase 1 known issues
The app now has a usable imported-image review/save workflow. T06 adds exact item splitting and explicit copy/share; T07 adds verified local purchase search and history. Physical camera is deferred. Save explicitly before leaving: backgrounding clears unsaved work. Encrypted contents/Keychain are verified in Simulator; SQLite structural metadata is visible, physical lock enforcement unverified, and backup/export/restore unavailable. The five-receipt T03 pilot recovered 57/66 exact purchase amounts, matched only 2/5 totals and reconciled 0/5 without correction; T05's reference-assisted round trips are not a replacement accuracy score. Human correction time and broader retailer accuracy remain unmeasured. Wallet contrast exceptions and six split audit classifications are individually documented; device accessibility/material behavior remains unverified. Current deployment target is iOS 27.0; device OS/signing must be checked later.

## Next recommended action
User tries the installed T07 Release, then approves physical iPhone setup and camera validation in the main chat. The main chat will coordinate that next phase; no physical-camera work has started.

## Latest task commit
Latest signed/pushed milestone: `23f4ef7` — `feat: add local purchase history and receipt search`. Search-detail follow-up commit message: `fix: separate search receipt motion and remove header clipping`. Previous wallet-transition commit: `4516a44` — `fix: synchronize wallet receipt transitions`. T06 split commit: `64f3987` — `feat: add exact receipt splits and soften wallet shadows`. Earlier accepted elastic-stack/sample commit: `2afe159` — `feat: add elastic receipt scrolling and demo receipts`. T07 milestone commit message: `feat: add local purchase history and receipt search`; the signed hash and GitHub synchronization are reported in the main chat.

## T05 design follow-up · 2026-10-08

The user requested a native design audit and redesign after seeing the empty wallet. Removed duplicate import/Original actions and decorative tab-like controls, tightened the Paper lift wallet, made primary actions explicit, reduced instructional clutter and moved storage details into an accessible sheet. Audit and native screenshots. Seven final native checks passed, including actual Photos/keyboard editing, unique Import, collection navigation, storage disclosure, delete cancellation/confirmation, large text and strict structural audits. Fresh Release signature/Debug-control exclusion verified; 12 specific measured/disabled contrast exceptions documented. T06 remains awaiting approval. Follow-up commit message: `fix: redesign wallet and receipt navigation`; exact signed commit hash is reported after GitHub synchronization.

## T05 Wallet interaction follow-up · 2026-10-08

The user specified the wallet at the top, oldest-to-newest paper order, newest-first layers, in-place expansion with directional departures/return, long-preview fades and customizable swipe actions. Archive moves out of the home stack; stars retain chronology; swipes reveal an action for a tap; deletion confirms. The prior empty-wallet illustration is restored at the user's request, and every paper has both a soft shadow and a contact shadow. Organization and swipe settings persist encrypted, preserving receipt evidence/revisions. [Current design](docs/WALLET_DESIGN.md). Commit message: `feat: add animated receipt wallet and swipe actions`. T06 remains awaiting approval.

Verification: 47 unit checks and 11 native UI checks passed; one physical-protection test remains skipped in Simulator. The native checks cover chronology, expansion/return, long papers, 30-receipt scrolling, swipe actions, archive/star/settings persistence, deletion confirmation, real Photos/keyboard import, and structural accessibility. Eight narrowly documented contrast exceptions remain, with no unresolved findings. Fictional light/dark/large-text screenshots and animation are in current evidence. Release build/signature and removal of Debug controls verified. This revision awaits user review; T06 remains unapproved.

## T05 Wallet visual refinement · 2026-10-08

The user identified clipped preview shadows, uneven return timing, covered/static swipe actions, paper blinking, missing length extension and an overly dark light-mode crown. Shadows now render outside the content mask. One retained paper silhouette grows/contracts with its torn edge, synchronized with neighboring papers in one animation transaction; a scrolled detail compensates for its reading offset on return. Glass action width/height grow with drag distance, remain inside the revealed gap, and the active row rises above neighbors. The light-mode crown is pale neutral. The previous empty illustration is retained. [Latest design and evidence](docs/WALLET_DESIGN.md). Commit: `fix: refine receipt paper motion and swipe controls`. T06 remains awaiting approval.

Refinement verification: four Wallet interaction and five native accessibility checks passed. Nine narrow contrast exceptions are documented with zero unresolved findings; structural checks remain strict. Reviewed fictional light/dark/empty/long-paper screenshots and opening/return animation frames. Final Release signature/Debug-control exclusion verified and the app installed/normally launched in the simulator. The historical unit/import baseline remains unchanged. Evidence. User design review and T06 approval remain pending.


## T05 bottom pocket, date selector and return layers · 2026-10-08

The wallet now stays at the bottom while papers slide out on an upward swipe and tuck back in on a downward swipe. Both viewport edges fade; previews alternate small tilts and retain layer shadows. Pulling past the last paper rubber-bands the pocket and papers together using their actual measured end. Returning from detail retains the selected paper's original depth, with newer paper and wallet in front throughout. Native graphical date review supports Cancel, Done and Clear without inventing an unknown date. The earlier empty-wallet illustration remains.

Verification: 48 unit passes, one physical-device skip and ten native passes. Three affected flow checks reran after disabling the invisible wallet's detail hit testing; two expansion/return and 30-paper/end-bounce checks passed with the final measured geometry. Nine narrow contrast exceptions remain documented, with zero unresolved findings. Fictional screenshots and motion frames were reviewed, including the joint bounce and return layers. Final Release build/signature/Debug-control exclusion verified; installed and normally launched in the simulator. Exact scope and evidence. Commit: `fix: refine wallet pocket motion and native date review`. User design review and T06 approval remain pending.


## T05 screen edges and tucked short stacks · 2026-10-08

A read-only Settings comparison confirmed that scrolling content continues beneath fixed controls and softens at the screen edges. Home and expanded paper now use native soft scroll edge effects with full-screen scroll bounds; the center-frame gradient mask is removed. One-, two- and three-paper stacks sit against the bottom pocket with 32 points tucked behind its front. A separate non-interactive backing conceals inserted paper and permits actual Import taps. All receipts also loses its hard clip and blank bottom spacer, allowing native bottom blur beneath the toolbar. Empty artwork, paper shadows/tilts, retained return layers and joint end spring remain.

Verification: eleven unique native cases are covered by ten passes in the final full run and a successful targeted audit rerun; only classification of three exact edge-obscured fictional list fragments changed between those runs, with no app-source changes. Twelve narrow contrast exceptions are documented, zero findings remain unresolved, and structural checks stay strict. The unchanged domain/date/storage unit baseline remains 48 passes plus one physical-device skip. Final Release signature and Debug-control exclusion verified; installed and normally launched in the simulator. Exact scope and fictional evidence. Commit message: `fix: align wallet papers and use native screen edge effects`. User design review and T06 approval remain pending.


## T05 leather wallet layers and paper appearance · 2026-10-08

The bottom wallet now resembles a landscape cognac leather pocket, with a scooped opening, raised welt, stitched sides/bottom, restrained grain and pressed serif mark. Light Mode uses lighter tan and Dark Mode uses deeper cognac. A separate rear panel sits behind all receipts; the front sits above them. Both panels travel together on opening, return and the final end spring, preserving the paper between the two layers. Empty artwork remains unchanged. Settings → Receipt paper offers Always white or Match appearance (the existing default). This encrypted preference changes paper and its text in previews, retained transition copies and expanded detail; wallet, native Glass and system controls retain their appearance. Older settings preserve swipe choices and default to matching appearance.

Verification: 49 unit passes and one physical-device skip for the final domain/settings/storage code, including legacy decoding and encrypted preference persistence; this unit run precedes the subsequent UI-only rear-panel refinement. Twelve unique native cases are verified: eleven passed in the full run, and the short-stack case passed on a focused rerun after replacing an invalid accessibility-container lookup with pixel measurements relative to the visible wallet heading. App sources did not change between those runs. After removing the rear panel’s clipped outer shadow, three affected rendering/transition cases passed again with final app sources; the other native checks precede this cosmetic change. One-, two- and three-paper stacks check actual rear/paper/front occlusion and return position. The appearance control checks dark/white preview and full detail, unchanged leather color, and both choices after process relaunch. Existing motion/swipes/date/import/accessibility checks remain covered. Twelve existing narrow contrast exceptions remain documented with zero unresolved findings; physical accessibility remains unverified. Final Release build/signature and Debug-control exclusion passed; the app is installed and normally launched in Simulator. Exact scope and fictional previews. Commit message: `feat: add leather wallet layers and receipt appearance settings`. User design review and T06 approval remain pending.


## T05 elastic stack and ten demo receipts · 2026-10-08

Receipt travel now varies continuously with screen height. Papers move fastest near the physical screen’s upper third, revealing more of a receipt, and converge to a small gap approaching the wallet. The projection preserves paper size, chronological order, reverse-scroll continuity, native inertia and the shared end spring. Only the projected viewport and a margin render. Immutable render snapshots prevent stale indices during receipt deletion or preview resets. Projected rectangles remain frozen during expansion/return, preserving original depth. Reduced Motion and accessibility text sizes retain the regular layout. Ten clearly marked fictional No Frills/Costco/T&T receipts were appended to the **normal Simulator wallet**, preserving the two existing receipts and preferences; a second launch added zero duplicates and retained all twelve records. Samples have varying dates, item counts and coupons, matching generated originals and exact totals.

Verification: 51 unique unit passes across the full 50-pass suite and the separate sample-preservation/idempotence case; one hardware-only skip. These unit runs precede a UI-only immutable-snapshot fix, with projection/domain code unchanged. Thirteen unique native cases passed across two disjoint final runs with identical final app/test sources; the new elastic case passed once more for final animation recording. Actual gestures measure different upper-zone/pocket gaps and speeds, reverse to within four points, and open/return from the projected frame. Short-stack back/paper/front pixel checks, thirty-receipt navigation, swipe/archive/star/delete, dates, appearance persistence and five accessibility/import checks also pass. Twelve existing narrow contrast exceptions remain with zero unresolved findings and unchanged strict structural rules. Three pre-existing review-screen invalid-frame runtime warnings recur in the same cases as the previous wallet run; assertions pass. Final Release build/signature and Debug/sample-control exclusion verified; Release installed and normally launched with the samples retained. Exact scope, fictional screens and animation. Commit message: `feat: add elastic receipt scrolling and demo receipts`. User design review and T06 approval remain pending.


## T06 exact splits and wallet-shadow refinement · 2026-10-08

Saved receipts now support local participants, individual/equal shared ownership, explicit adjustment policies and source-confirmed tax scopes or an accepted unknown-applicability fallback. Signed integer allocation sums exactly; separate positive/negative cumulative owner buckets balance extra cents across repeated shared items. Assignments remain inside authenticated encrypted receipt payloads. Revision changes clear finalization/confirmation and rebase surviving identities; incomplete/draft receipts cannot finalize. Copy and native Share are deliberate actions on a committed current-revision summary. Main chat also added a 32-point feather to the pocket backing, softening side shadows while preserving solid lower occlusion and front/back layers. Split Done stays single-line, Save uses one native Glass surface and Finalize retains its prominent hierarchy.

Verification: 73 hosted unit passes plus one existing physical-protection skip; current domain/store/workspace/unit-test sources are unchanged after the UI-only refinements. Independent main-chat Fraction oracle: 40/40 actual allocator cases. Nineteen unique native cases are verified across scoped runs: eight final affected cases in UI14, its sole contrast failure replaced by the focused passing UI17 audit with unchanged app sources, and ten unaffected cases retained from UI13 before the last UI-only refinements. Strict structural audits have zero waivers/findings. Final contrast findings comprise three measured black labels, one exact disabled Finalize control and two toolbar-occluded Form nodes explicitly marked unmeasurable; there are no participant exemptions or unresolved visible findings. Nine baseline, six final-flow and one focused-audit invalid-frame warnings are attributed to actual cases in the evidence, along with two hosted QoS warnings and nonfatal diagnostics collection. Fictional final light/dark/large-text/share/restart and wallet-shadow captures were visually reviewed. Release build/ad-hoc signature/Debug-hook exclusion passed; combined Release installed/normally launched with all twelve encrypted normal-wallet records unchanged. Simulator handed back; no implementation-chat commit/push or T07 work. [Contract](docs/SPLITTING.md), actual evidence and source scope, fictional captures.

Commit message: `feat: add exact receipt splits and soften wallet shadows`. Main-chat independent review is recorded in the review evidence. User acceptance is pending; T07 requires separate approval.

## Wallet detail transition fix · 2026-10-08

Previous task: T06 exact receipt splitting and feathered wallet shadows are implemented, signed and pushed. Current milestone: M3, with this user-requested interaction refinement before T07. One frozen visible stack now handles the transition. The tap action captures the actual projected positions; papers above the selected receipt exit upward, while papers below and both wallet panels exit downward. All fade out, and return reverses them simultaneously with the selected paper while retaining depth. The selected paper expands its torn-bottom surface in place. A bounded 0.38-second animation avoids the spring completion delay; detail-scroll updates remain inside the selected-paper subtree, and return no longer flashes an original-image loading indicator. Reduced Motion keeps its short fade.

Verification: seven affected native cases and two focused geometry unit cases passed with final sources, plus a passing recorded repeat. Screenshot OCR proves the settled detail contains only the selected merchant across nine cycles in 13/30-paper wallets; long-detail scrolling and newest-after-end navigation remain covered. Return X/Y stay within two points. Final motion was reviewed at 50-millisecond samples after fixing an initial layout-observer race. Strict structure audit has no findings, twelve existing contrast diagnostics retain their narrow classifications, and two existing startup invalid-frame warnings recur outside the repeated transition regression. Release build/signature/Debug-hook exclusion passed and was installed/normally launched. Twelve normal encrypted receipts, originals and preferences are unchanged. Final evidence and limits.

Commit message: `fix: synchronize wallet receipt transitions`. Next task: T07 local purchase search and history, awaiting user approval. No T07 implementation started.

## T07 purchase history and local search · 2026-10-08

Approved T07 adds memory-only merchant/item/SKU/original-text search, Unicode folding and finite abbreviations, newest-first month groups, store/month filters and explicit archived inclusion. Results preserve current/original/removed/unlinked provenance and open existing evidence; no plaintext disk index, schema migration, cloud or model call. Committed create/edit/delete and privacy lifecycle update or clear search state. The fictional imported-image walkthrough covers actual Vision/parser, native correction/review, exact final split, copy/share, search/source and process restart.

Verification: 83 hosted unit passes, one hardware-only skip and seven unique native cases across the explicitly scoped runs. The initial seven-case run passed; independent visual review then found large-text Reviewed occlusion. The paper now clears the measured status row while preserving regular 52-point geometry. Rendered clearance/full-label OCR and match details/source/strict structural audit pass in the final affected rerun; retained-return pixel/origin assertions pass across nine cycles in 13/30-paper wallets with the same final app sources. Five unaffected checks and all unit/domain/store evidence precede this two-file UI-only fix. Release rebuilt/signature/Debug-control exclusion pass. Normal encrypted wallet hashes remain identical, without decryption/export/Photos access. The 500-record fictional sample loads in 41.6ms, indexes in 36.3ms and measures 79.5ms median/80.4ms maximum per six-query batch in Simulator. [Contract, demo review and remaining phone issues](docs/SEARCH.md), exact evidence/source scopes. Main-chat review matched all 43 source fingerprints, inspected actual xcresults and fictional captures, and passed 30 independent matcher checks. Verified Release is installed and normally launched; all twelve encrypted receipts, originals and preferences are unchanged. Independent review. User review remains pending. No camera work started.

## Search detail motion and clipping follow-up · 2026-10-08

Previous task: T07 local purchase history/search, signed and pushed as `23f4ef7`. Current milestone: M3 demo refinement. The user requested a gentle upward fade when opening a search result and reported a hard cutoff beneath the match header. History detail previously mounted the wallet lift scene beneath a fixed context inset. It now mounts a direct reading view with a 0.22-second, 12-point upward fade; context, status, full paper and footer share natural scrolling with native soft system-bar edges. Home wallet lift/return code is unchanged; Reduced Motion uses a brief fade only.

Five affected native cases pass across two source-identical runs: long-paper/header scrolling, receipt-level and item navigation, original/SKU/removed evidence, large text and strict structural accessibility, edit/archive/delete/relaunch, and repeated home-wallet returns. Reviewed fictional top/bottom/large-text captures show cleared status and a fully reachable torn-bottom paper. Release build/signature/Debug-hook exclusion pass; verified Release installed and normally launched. Twelve encrypted normal receipts, originals and wallet preferences are unchanged. No new domain/storage/splitting arithmetic or accuracy claims. Diagnosis, source scope and screenshots. Commit message: `fix: separate search receipt motion and remove header clipping`. Next phase remains physical iPhone setup/camera testing, awaiting user approval.

### Phone layout refinement (2026-10-08)

The review's explicit clipping and fixed blank spacer caused the visible bottom frame. Native soft edges and a bottom safe-area bar replace that arrangement. The home reader also inherited an oversized container from the retained stack: its geometry is now fixed to the scene, it reserves the complete action-bar inset, and its closing position compensates the native scroll inset. All requested paper/footer controls remain reachable; the wallet front/back/backing share bounded, slower movement. The user's Xcode Personal Team settings remain local. Verification and earlier failed footer iterations are recorded in the scope manifest. Physical camera work is still separate; the user can update the already-installed phone demo with Xcode Run.


## 2026-10-08 — Sliplet rename

Renamed the app display name, Xcode project, shared scheme, Swift module, source and test directories, current documentation and development scripts to Sliplet. Origin now points to `git@github.com:mobyyyc/Sliplet.git`; the renamed GitHub main branch matched the pre-rename local HEAD. Bundle, Keychain and authenticated encryption identifiers remain stable to preserve existing installations and receipts. Personal Team signing settings stay local.

Validation: renamed hosted test suite passed (84 tests, one skipped, zero failures). Simulator Release build passed; its Info.plist reports Sliplet for display name, bundle name and executable while retaining the installed app bundle identifier. Installing and launching the renamed Release preserved all 12 encrypted receipts, 12 original assets and wallet preferences.
Physical iPhone SDK Release compilation also passed with signing disabled.

## 2026-10-08 — Native control and wallet paper refinement

Removed receipt silhouette alpha fades; kept long-preview item text fading on opaque paper. Added the contact shadow to the leather front. Shared regular native prominent/secondary styles now serve home, reader, review, source/retry actions and split. Split uses the same native safe-area action bar; custom label padding and large-size overrides were removed. Reader scroll height now follows the actual content/footer, with only a 12-point finishing margin; the native bar reserves its own height. Seven UI cases and both Simulator/physical SDK Release compilations passed. Fictional visual evidence: UI component verification.

## 2026-10-08 — Continuous receipt morph and navigation-height actions

Bottom actions now measure 44 points at standard text size, with native glass proportions and accessible growth. The wallet freezes the clicked rectangle before navigation, measures the full reader before expanding, and drives position/length/tilt/content from one animatable value. Its full scroll canvas stays stable during return, preventing collapse-induced offset clamping; return geometry uses the last reader position and retains the original layer. Review decoding and unchanged receipt rows avoid geometry-only rebuild work. Six final native UI cases, both Release SDK builds, and sampled upward/downward entry/return recordings passed. Fictional motion evidence. Physical phone smoothness review remains pending.

## T08 — Guided camera capture · 2026-10-08

Previous task: continuous paper transitions and navigation-height actions, committed/pushed as `c6942d1`. The user now authorized adding Take a photo to Import. The new full-screen camera uses rounded corner guides, soft control shading, native glass actions and a familiar shutter. A photo check provides Retake/Use photo before the existing local recognition/review/save path. Original encoded bytes and orientation are preserved; the guide does not crop. Permission/restricted/unavailable/error paths, serial capture work and privacy lifecycle handling are included.

Six unique UI checks passed; the three affected capture/layout cases passed again after final frosted-guidance and landscape refinements. Both Release SDK builds, Simulator signature, purpose-string and Debug-injection-exclusion checks passed. Twelve encrypted normal receipts and originals match the historical baseline; current settings are unchanged across final verification. Current milestone: M4 camera capture implemented, physical testing pending. Next: physical iPhone camera/receipt-sharpness review after approval. Planned commit message: `feat: add guided receipt camera capture`. [Flow and device steps](docs/CAMERA.md).

## T08 privacy and receipt-status follow-up · 2026-10-09

Previous task: guided camera capture (`8cd0246`). Current milestone: usable demo polish and device preparation. Completed receipts now use a corner checkmark in previews and wallet/history detail; routine review/saved labels are removed while incomplete warnings remain. Optional Face ID app lock defaults to a five-minute return delay, uses passcode fallback, gates store opening, requires fresh authentication at launch, and verifies changes that weaken protection. Existing encrypted receipt storage remains unchanged.

Ten lock/lifecycle unit checks and eight final native UI checks passed, including cancellation, retry, immediate return, grace return, settings, wallet/history checkmarks, repeated home transitions and long-paper bottom clearance. Simulator and unsigned physical SDK Release builds passed. The recurring alert came from a disposable XCTest runner missing its test launch environment; it was uninstalled and command-line UI tests now clean it up on exit. [Implementation and iPhone checks](docs/APP_LOCK.md), validation.

Next task: guided physical iPhone test of Face ID/passcode and camera capture, awaiting user approval.

## T08 screen-bottom cover follow-up · 2026-10-09

Previous task: app lock and receipt checkmarks (`ea03a41`). Current milestone: demo visual refinement. The wallet’s upward motion lifted the fixed-size pocket backing off the bottom safe area, exposing receipt paper below the controls. The backing now grows by the upward travel so its top follows the wallet while its bottom keeps covering the screen. Existing feathering, wallet motion and control positions remain intact.

The old source reproduced the issue during partial scrolling. Two native cases passed after the fix: bottom pixel coverage through both scroll directions with a tappable import control, and repeated receipt detail/return layering and position checks. Both Simulator and unsigned physical SDK Release builds passed. Before/after and validation. Next task remains the guided physical iPhone camera and Face ID check, awaiting approval.

## Physical-device feedback and next-version planning · 2026-10-09

The user tested Sliplet on their iPhone 15 Pro and reports that Face ID and the rest of the app work well, while receipt recognition is poor. Record this as user device feedback; quantitative receipt accuracy, correction time and hardware-protection certification have not been established by this report. Recognition is now the main usability bottleneck.

A draft v0.2 roadmap proposes diagnosis, capture/layout experiments, retailer parsing, faster correction and personal release/restore readiness, followed later by purchase memory. It preserves the established interface and offline core. Recognition privacy and next-test audience preferences are pending; implementation requires approval of the next task. No app code or extraction settings changed for planning.

### v0.2 preferences confirmed · 2026-10-09

The user confirmed that recognition must remain entirely on-device for the next version and that the next build is for personal testing to improve everyday accuracy. Cloud evaluation and friend/TestFlight distribution are outside v0.2. These preference replies do not approve the proposed recognition audit; implementation remains pending explicit approval.

## Phase 2 task preparation and archive · 2026-10-09

At the user's request, archived the seven completed Phase 1 implementation chats (T01–T07) while preserving their project records and evidence. Created five corresponding Phase 2 chats: recognition failure audit, capture/document layout, retailer parsing, faster corrections and personal v0.2 release readiness. Each initial turn only read planning documents and confirmed that dependencies and separate main-chat approval are required; no evaluations or implementation started. Main and the five chats are grouped in “Sliplet · Phase 2” in execution order.

TASKS.md now records scopes, dependencies, validation requirements and actual chat IDs. Updated the workflow and roadmap to reflect prepared chats and continued one-task-at-a-time approvals. Recognition stays entirely on-device and the build is for personal testing. Next task: P2-01 recognition failure audit, awaiting approval.

## P2-01 recognition failure audit · 2026-10-09

The user approved P2-01 in Main. Its implementation is complete and ready for independent Main review; acceptance and signed commit/push are pending. An isolated Mac worker compiles the unchanged app recognizer/parser/domain files and never opens a receipt store, touches Keychain or installs an app. It resolves the renamed repository's original inputs by checked hashes, preserving archived evidence and the user's uncommitted Personal Team signing edits.

The checked five-purchase historical pilot reproduces exactly. Frozen-OCR current Swift parsing and 10 fresh Vision/Swift requests match its 57/66 exact purchase amounts, merchant/date 3/5, subtotal 4/4, total 2/5 and zero reconciled receipts. Five repeat pairs agree. Missing-purchase proxies are nine; all-line omissions/extras are 12/1. Six missing-line proxies suggest association problems, three retain description/amount together, and three leave capture/OCR/transcription unresolved. These are automated suspects requiring source adjudication, not proven camera/OCR defects. Both No Frills incorrect merchant headers already contain the checked brand. Per-store counters and ranked later experiments are in the audit report.

Measured Mac process-wall latency is 249 ms median / 322 ms maximum on five first passes after framework warmup; actual phone latency, correction time and photo-quality ratings remain pending. Swift correction-operation proxy is 20 and excludes quantity changes. Twelve new audit/scorer/privacy checks and 14 historical tests pass; independent read-only evidence verification passes. Source hashes, commands and safe aggregates are under `docs/evidence/p2-01/`; original images, checked amounts, OCR, per-receipt failures and a read-only source comparison page remain ignored under `private-receipts/evaluation/p2-01-final/`.

Only five originals exist; all other local image files are previews or fictional fixtures. All five purchases remain exposed development data, with zero unseen held-out purchases. The user confirmed these five checked receipts are sufficient for P2-01; no further collection is required for this handoff. A future balanced plan toward 30 requires 25 additional distinct purchases (eight Costco, eight No Frills, nine T&T), grouped by purchase with a 21-development/nine-held-out target. Optional future diagnostic inputs: one troublesome original phone photo per store and human-checked references/grouping where available; phone timings need actual cold/warm processing and source-review/edit/save observations. Their collection did not block the useful baseline audit.

No production recognition changes, cloud inference/uploads, Apple Intelligence requirement, phone/simulator store changes or future-milestone execution occurred. P2-02 capture/document-layout remains awaiting independent P2-01 acceptance and separate user approval. This task made no commit/push and sent no messages to other chats.

### P2-01 independent Main acceptance · 2026-10-09

The user confirmed use of the five checked receipts first. Main independently reproduced archived and current-production scores without using the audit scorer, passed the final 12 audit checks and the unchanged 14 historical evaluation checks, and verified the final private run against source/original/archive/signing fingerprints. The public aggregate exactly matches final private evidence. All 46 existing app/test sources and the local signing diff match the pre-task snapshot. The audit is accepted; no app rebuild or installation is needed for unchanged production sources. Independent review.

Milestone: Phase 2 recognition diagnosis complete on the checked development sample. Signed milestone commit message: `eval: audit on-device receipt recognition baseline`. Next: P2-02 capture/document-layout experiments focused on row/price association, pending separate user approval. New held-out purchases, source adjudication and physical-phone latency/correction timing remain future measurements.

## P2-02 capture/document-layout comparison · 2026-10-09

Previous task: P2-01 independently accepted/pushed as `52fff21`. Main conveyed separate user approval for P2-02. The approved experiment is complete and ready for Main review; this chat made no commit/push and did not dispatch P2-03.

Compared unchanged current accurate Vision text/grouping, detached-price association, stricter raw column association, Vision document lines, native document tables and document-price association on the same five checked exposed development purchases, twice each. All 60 requests succeeded; all 30 full parsed repeat pairs agree, including currency/numeric quantity after removing generated IDs. Baseline matches accepted P2-01 full output on all five. Document recognition recovered 45–46/66 exact purchases versus baseline 57/66, with more omissions/extras and three wrong matched purchase amounts. Text association retained 57/66 and improved one T&T total, but added one or three No Frills extra-line proxies. No candidate meets the no-regression gate; production remains unchanged. This negative result avoids promoting an unsupported replacement.

Actual native table rows were used: 69 rows across three images, with no missing/duplicate-cell-ID fallback; two images had no tables and retained line grouping. The evaluator conserves every source observation exactly once in output grouping and keeps parser/issue IDs linked to raw evidence. No crop/perspective treatment was chosen without an established capture defect. Original encoded images/orientation, installed receipts, normal phone/Simulator stores, Keychain/bundle IDs, drafts, money/cancellation rules and uncommitted Personal Team project settings were preserved.

14 layout/label/provenance/ambiguity/long-source checks, 12 audit checks and 14 historical evaluation checks passed. Mac worker build, iOS 27 SDK typecheck and read-only score/hash verification passed. All 33 production Swift app sources match accepted HEAD. Sixteen fictional OCR requests cover all eight EXIF orientations and retain full-page ends/stable oriented coordinates; a 480-observation replay conserves long-source membership. The fictional Chinese glyphs were not recognized, and real captured OCR contains no CJK characters, so mixed-language OCR quality remains unmeasured despite Unicode/SKU preservation in supplied-observation grouping tests.

Mac evaluator wall medians range from 247 to 636 ms; baseline is 255 ms, document lines 283 ms and native tables 287 ms. These include startup/serialization and a second grouping computation, had exercised framework caches and briefly overlapped fictional orientation/typecheck work. They are not controlled phone speed comparisons. No unseen validation, human correction seconds, phone latency/cancellation timing or physical highlight checks were collected. No user input is required to finish this approved experiment. Report and Main handoff, safe counters/hashes, commands and limits. Main owns independent acceptance, signed commit/push and next-task approval.

### P2-02 independent Main acceptance · 2026-10-09

Main independently reproduced all six variants and all retailer counters from captured parser results and checked labels without importing the scorer. Public/private final aggregates agree; all 46 tracked app/test files and the exact local Personal Team signing diff are unchanged. The captured worker hash matches and the temporary parser differs by exactly the evaluation row-provider call. Main passed the final 14 layout checks and read-only verification. Accepted as a negative experiment; production remains unchanged. Commit message: `eval: compare on-device document layout recognition`. P2-03 retailer parsing is the next proposed task and remains unstarted pending user approval. See Main acceptance.


## P2-03 retailer parsing accuracy · 2026-10-09

Previous task: P2-02 independently accepted/pushed as `1e5680b`; P2-01 accepted as `52fff21`. Main conveyed separate P2-03 user approval. Production deterministic parsing now uses canonical unpriced retailer headers, evidence-scoped No Frills transaction dates, constrained detached price/summary pairing, actual quantity/unit boundaries and printed-extension checks, linked uncertainty and contradictory-total handling. Original text OCR/grouping, explicit currency uncertainty, printed integer cents, source review/manual edits/Save draft, stable storage identities and installed data remain intact. Wrapped/numeric detached rows without enough evidence stay visible; no speculative SKU removal, payment-total substitution or broad pairing.

Identical frozen OCR and ten fresh local Vision requests on five exposed development purchases agree: merchant/date 3/5→5/5, totals 2/5→3/5 and correction-operation proxy 20→14. Exact purchases stay 57/66 and all-line amounts 61/73; omissions stay 12, extras fall 1→0, wrong matched amounts remain zero and no receipt reconciles. Per-store correction proxies: Costco 8→8, No Frills 9→5, T&T 3→1. No measured retailer accuracy regression; this is a limited interpretation improvement. Zero held-out purchases, no label changes or receipt-ID-specific rules. Quantity/unit accuracy, actual review seconds and phone latency are unscored.

60 native unit cases (22 new parser, 21 workflow, 15 exact split, two domain) pass with zero failures/skips in a disposable Simulator. Forty-eight evaluator checks pass. Before/after Mac workers, Simulator Debug tests and unsigned physical iOS Release SDK build pass; final read-only evidence/provenance/source/signing/label/original/archive preservation verification passes. Main independently passed 11 final fictional checks and rescored all variant/store counters without importing the scorer. Only Parsing.swift changes among 46 pre-existing app/test files; Personal Team signing diff is unchanged. The isolated Simulator is removed; normal installed data was not accessed.

Mac parser median increases 9.4→36.6 ms. Fresh process-wall median is 269 ms; initial OCR has a 24.2-second outlier while its repeat is normal. Cause remains unestablished, and capture later briefly overlaps physical build/result work. This does not certify physical-phone latency or absence of a speed regression. Report and limits, safe aggregate, validation. Private images/OCR/labels/captures remain ignored; no cloud/model inference or Apple Intelligence dependency. China-market iPhone 15 Pro remains the personal target. Implementation is ready for final Main acceptance and signed commit/push; this chat made no commit/push or outgoing messages, and did not start P2-04/P2-05. Next proposed task: P2-04 faster corrections, requiring separate Main/user approval after acceptance.

### P2-03 independent Main acceptance · 2026-10-09

Main independently compiled the final parser and passed 11 fictional checks, eight protocol checks and final read-only verification. Independent scoring reproduced all three variants and retailer counters without importing the evaluator scorer. Public/private aggregates and captured source hashes match; accepted before-parser code differs only by the metadata shim. Only Parsing.swift changes among 46 pre-existing app/test files, with 45 unchanged; the exact local signing diff is retained. Inspected native evidence confirms 60 passes/zero failures and an unsigned iPhone SDK Release build. Accepted as a limited field/interpretation improvement, with 57/66 purchases and zero held-out samples; phone latency and actual review time remain unverified. Commit message: `fix: improve on-device retailer receipt parsing`. P2-04 faster corrections is proposed next and remains unstarted pending user approval. See Main acceptance.


## P2-04 faster receipt corrections handoff · 2026-10-09

Previous task: independently accepted/pushed retailer parsing (`a1f0a797331d726188733115a5cbc14bc2a2dfda`). Main conveyed separate P2-04 approval. Compact Check first guidance and a transactional focused original-photo editor are implemented. Amounts are immediately reachable; description/quantity/amount have distinct focus targets, and Cancel discards local edits. Explicit add/link actions preserve original OCR/IDs/boxes and encoded images. Scoped deterministic advisory checks persist in drafts, reopen after relevant changes, and allow partial edits while keeping the remaining group pending. Full source confirmation and exact reconciliation remain mandatory before Finish; drafts cannot finalize splits. No OCR/parser replacement or re-recognition feature was added.

Forty-eight unique unit cases pass (36 unchanged workflow/split plus 12 correction). The final two scoped native methods pass with no failures/skips, including actual field-value routing, difficult light/dark draft restart and long dark Original return/full source check/Finish. The larger native run retains four passes and one timeout; earlier immediate Split Done → Edit and driver failures, invalid-frame runtime warnings and unit priority warning are recorded. Final unsigned iPhone SDK Release passes. Fictional last-row navigation: 18 full-form gestures versus zero focused-editor gestures; this is navigation evidence, not human time or accuracy. Safe native captures were visually reviewed; the task runner and disposable Simulator were removed after evidence export. Report/phone protocol, commands/results/limits, source hashes.

Main independently verified final domain hashes, stable provenance/signatures, partial/save gates and compact grouping on five exposed captures. Forty-two pre-existing app/test files are unchanged; five changed, and the local signing diff is untouched. Main verified all five originals, checked references and 186 prior private evidence files unchanged. Existing accuracy counters remain 57/66 purchases, 61/73 all-line amounts and 3/5 totals; no receipt reconciles automatically, no held-out purchases and no human phone timing collected. Real correction effort, under-30-second target, physical source alignment/accessibility, shortcuts and phone responsiveness remain pending. Main owns independent acceptance, user walkthrough and signed commit/push. This chat makes no commit/push or outgoing messages; P2-05 remains unstarted.

### P2-04 independent Main implementation acceptance · 2026-10-09

Main reviewed the focused correction implementation and final fictional screens, verified all 51 app/test Swift hashes, and confirmed 42 baseline app/test/resource files unchanged with only the five expected pre-existing source changes. The independent compiled guidance check matches final domain hashes and covers all 72 unpriced source IDs, deterministic signatures, persistence/provenance and partial correction/Save draft gates. Five original photos, checked labels and 186 accepted prior private evidence files remain unchanged; the exact local Personal Team signing diff remains uncommitted.

Final native scoped evidence independently reports two passes/zero failures/skips for field routing and persisted drafts in light/dark, plus long dark Original return/full source confirmation/Finish. Twelve final correction cases and 36 unchanged workflow/split cases pass across scoped bundles. The broader UI run retains its four passes/one timeout and frame warnings; earlier unit priority-inversion warning is retained. Final unsigned iPhone SDK Release compiles; no physical-phone installation or timing claim. Main inspected original-return recording and final source-confirmation/detail screens. The disposable Simulator is absent and normal Simulators remain.

Implementation accepted; actual human correction time, physical source alignment/accessibility, immediate Split Done → Edit and phone responsiveness remain pending. Recognition accuracy is unchanged from P2-03; no under-30-second or 95-percent gate is certified. Milestone commit message: `feat: add focused receipt corrections`. Next proposed task: P2-05 portable encrypted export/restore and personal v0.2 release checks, awaiting separate approval. Main review, phone walkthrough.

## P2-05 personal backup/release handoff · 2026-10-09

Previous task: focused corrections accepted/pushed by Main (`50e1fb0`). Main conveyed separate user approval and confirmed user-chosen backup passwords plus merge-only restore. Implemented native export/restore forms and explicit Files pickers, portable fixed-cost PBKDF2/AES-GCM frames, bounded encrypted staging and one-transaction merge. Existing IDs/revisions win, collisions reject, originals and all receipt/review/split history survive re-encryption under another device key. Local wallet/security settings stay unchanged. Wrong passwords/corruption, cancellation/lifecycle and upgrade behavior are checked with fictional isolated stores. The actual Files round trip exposed a dismissal/password callback race; the picker coordinator now owns its captured transient password through selection/cancel.

Current-source unit/native evidence, retained earlier failures, build paths/source hashes, exact counts, independent-decryption fixture and byte-identical isolated upgrade are in P2-05 validation. Full prior unit pass/one hardware skip and scoped final backup/migration checks are distinguished. Native light/dark forms, preview/Add, kept conflict, restart, Files cancellation/save/selection, background clearing and swipe dismissal have bounded coverage. Personal release protocol and unmeasured targets. The unsigned iPhone candidate uses build overrides for v0.2/build 2 and preserves the exact existing signing diff. No commits/push, chats/agents/outgoing messages, normal stores, phone installation or real-data uploads. Main acceptance and the user's physical-phone sessions remain pending; no release-accuracy/correction-time certification.

## P2-05 Main implementation acceptance · 2026-10-09

Accepted portable password-encrypted backups and merge-only restore after independent format/transaction/session review, 12 independent password-only decryption checks, final source/screenshot hash checks, native Files lifecycle results and unsigned v0.2/build 2 verification. Scoped backup/migration tests pass 14/14; final export lifecycle tests pass 2/2. Reviewed upgrade evidence retains three fictional receipts and an identical encrypted database. Private files (3,625), the normal wallet and the exact preexisting signing diff are unchanged; both disposable Simulators are removed. Earlier failures and runtime warnings remain recorded. Main acceptance. Commit message: `feat: add portable encrypted receipt backups`. Next proposed task: guided personal v0.2 iPhone upgrade/backup/offline/correction walkthrough. Physical behavior and release accuracy/time goals remain pending; no phone installation or accuracy certification.

## Personal v0.2 phone walkthrough started · 2026-10-11

User approved the guided test and confirmed their iPhone 15 Pro is connected and unlocked. Main is preparing the signed Release v0.2/build 2 candidate using the existing signing settings and stable bundle. No physical acceptance result is claimed. Wallet preservation, real Files/password paths, offline camera and human correction observations remain pending. Guide.

Preparation result (2026-10-11): signed Release v0.2/build 2 compiled and verified, then installed over the existing 0.1/build 1 app on the user-selected iPhone 15 Pro. Device metadata confirms 0.2/2. The launch request was rejected because the phone locked; user unlock/manual opening remains necessary. No uninstall/reset, source-code change or private phone data extraction occurred. Actual wallet retention and hardware behavior await user observation. Preparation evidence.

## Initial phone checks and icon concept · 2026-10-11

User reports all three initial checks passed: app opens/unlocks, saved receipts are present, and an existing receipt original opens. Password backup/restore, offline capture, focused-correction timing and remaining physical checks are still pending. User additionally requested an app icon; the first wallet-and-receipt design is saved for review in [icon concept](docs/design/SLIPLET_ICON.md), with no app asset or installed-icon change yet.

## Approved icon applied and phone updated · 2026-10-11

Applied the approved leather-wallet/receipt icon in a standard opaque 1024-pixel iOS asset, selecting AppIcon in Debug and Release. Signed v0.2/build 3 compilation and icon/signature checks pass; device metadata verifies build 3 after in-place installation and launch on the user-selected iPhone 15 Pro. No uninstall/reset or app-source behavior change. Personal Team values stay local and uncommitted. Verification. Initial three phone checks previously passed; backup, offline receipt and timed correction checks remain pending.


## Phase 3 UX repairs · 2026-10-12

User authorized the whole audit/repair pass. All five Phase 2 chats were archived, the sidebar section renamed Sliplet · Phase 3, and Main remains the only coordination chat. The repair plan records 21 findings covering the app's main surfaces and lifecycle. Saved full review survives entering/no-op editing; real value changes require reconfirmation. Reverse swipes close continuously before exposing the opposite action. Unchanged Cancel/Finish avoids needless prompts, revisions and split invalidation. The home reader retains its position through editing, background work prepares originals/index/input, and metadata changes reuse normalized evidence. Native Back, split same-ID saves, keyboards, large-text actions, source zoom/resize, actual-screen edge fading and search hit regions are corrected.

The candidate uses project defaults 0.3/build 4. Verification uses fictional data in a task-created Simulator; exact results, earlier failures and limitations are retained in Phase 3 evidence. Original receipt files, recognition/parser/storage identities and local Personal Team settings are preserved. No phone installation or zero-lag claim. Next proposed task: approved in-place phone update and the Phase 3 UX walkthrough.

Final Phase 3 verification: 147 unit passes / one physical-only skip; 13/13 final native methods and passing latest outcomes for 30 distinct native methods across scoped runs. Final UI runtime-warning count is zero; the unit priority warning and earlier failures remain recorded. Signed 0.3/build 4 candidate passes signature/version/bundle/team/Debug-exclusion checks. All 3,625 private files match the start snapshot; parsing/storage/backup sources are unchanged. Evidence. Implementation is complete; phone installation and physical UX acceptance await the next approval. Milestone commit message: `fix: refine native receipt interactions and responsiveness`.


## P4-02 automatic checkpoint — 2026-10-13

Approved in Main. Seven automatic variants completed 70/70 attempts with 35/35 stable repeats; baseline matches P4-01. Language correction improves parser purchase recovery 53/66 to 54/66 without losing checked lines; automatic bounds (52/66) and strips (47/66) regress and are rejected for blanket integration. Eight-orientation coordinate gate and ten fictional evaluator checks pass. Original receipts, historical evidence, production source and signing diff remain unchanged. See interim report.

The private local source-review page is open for the user to verify one literal transcript and region. The human-assisted tests remain unrun until export; P4-02 is not complete and no next task is approved. CAD default preference recorded as editable user context, separate from printed currency. No checkpoint commit/push or phone update yet. Dedicated task Simulator is retained only for the pending assisted comparison.


## P4-02 completed — 2026-10-13

User supplied two checked Costco transcripts. Three literal edits produce unchanged parser recovery (33/37 purchases, totals 0/2); exact transcript preservation and independent count verification pass. Both sources reported no printed currency identifier. Region flags had no rectangles, so the original export is preserved and a documented derivative runs transcript-only; no manual-region result is claimed. The automatic seven-variant matrix passed 70 attempts/35 repeat pairs. Production app source remains unchanged.

Next proposal requires approval: P4-04 interpretation and field conversion before adaptive OCR P4-03. Apply the already selected visible editable CAD default as user context, preserve financial ambiguity and provenance, and address verified parsing failures. No future task has begun. See final diagnostic report.
