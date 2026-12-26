# P35-01 · Local receipt recognition baseline

Production snapshot 1a12411. The audit changes no shipping behavior. All five checked purchases are exposed development data. There are zero held-out purchases. Repeat reads measure stability and never increase the accuracy denominator.

## Reproduce locally

From this checkout on a Mac with Xcode 27.3, Python 3.9+, the original private pilot corpus and Git history containing e3c90e1, run

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer python3 scripts/recognition-baseline.py
```

The runner recovers the pinned offline audit and scorer from local Git, runs its synthetic tests, compiles the current Swift worker with optimization, and writes a new restricted directory under ignored private-receipts/evaluation. Keep all capture files local. No API, app database, account, or model download is needed. Only aggregate counts and timings go to stdout.

ReceiptWorkspace.localRead uses the original image for identity adjustments. This benchmark exercises ReceiptImage.decode, ReceiptRecognitionJob.run with default settings, and ReceiptParser.parse. The worker records the production row IDs for diagnosis outside parser timing. VisionTextRecognizer uses accurate Vision OCR with supported English, French and Chinese languages, one candidate per observation and language correction off. The adaptive second pass is disabled by default. The parser groups by geometry, applies merchant and line rules, and extracts summary fields. The review editor's manual region reread is outside this path.

## Results

The pinned scorer matches kind and normalized printed description, consumes duplicates once and compares exact integer cents. A changed display name can fail this test. Unknown references are excluded. Each of two runs replayed archived OCR and read each original twice. All five normalized parser results matched the frozen replay and the repeat within each run on scored fields. This does not imply identical OCR, boxes, quantities, or IDs.

| Metric | Earlier P2-01 capture | P35-01 |
| --- | ---: | ---: |
| Merchant | 3/5 | 4/5 |
| Date | 3/5 | 4/5 |
| Printed subtotal | 4/4 | 4/4 |
| Printed total | 2/5 | 3/5 |
| Exact product lines | 57/66 | 57/66 |
| Exact lines including adjustments | 61/73 | 61/73 |
| Unmatched reference lines | 12 | 12 |
| Unmatched output lines | 1 | 7 |
| Correction operations proxy | 20 | 23 |
| All line amounts sum to printed total | 0/5 | 0/5 |

Both missing totals were withheld. One had the expected amount token somewhere in OCR. Of the three receipts with a total, none balanced. Strict product precision is 57/61, recall 57/66 and F1 89.8%. No matched product had a wrong amount. Nine product lines and three discounts failed to match. Four products and three discounts appeared as unmatched outputs. Five of those seven shared a kind and amount with an unmatched reference on the same receipt. Do not treat these as confirmed inventions or recover them by amount alone.

Production grouping diagnostics for the 12 unmatched references found both tokens in different rows for six, together for three, only the amount for two and only the description for one. These are search clues. Repeated prices, multiline descriptions, changed names and capture quality prevent causal attribution. Audit name normalization and row association before replacing the OCR engine.

## Performance and evidence limits

Mac process timings across ten fresh reads per run, including worker startup. Run one median 360 ms, maximum 23,239 ms with 23,070 ms in Vision. Run two median 361 ms, maximum 417 ms. Run two stage medians were 7 ms decode, 224 ms Vision and 116 ms parsing. The single long stall has no established cause. Measure cold and warm runs separately on iPhone.

The current capture verifier checked original, archive, source and project hashes, purchase separation, rescoring and repeated outputs. All 15 responses per run conserved the observation IDs through initial grouping and all emitted lines referenced existing observations. The historical five scores were independently reproduced. The old project file hash was unavailable from Git, so full historical signing-project verification remains open.

No iPhone performance, photos newly taken in-app, crop edits, PDFs, human correction time, accessibility, quantities, units, tax flags, discount ownership, cloud models or Apple Intelligence were evaluated. These numbers do not establish release accuracy.

## Next decision

P35-02 should preserve source spans, row geometry, raw and display names, explicit unknowns, currency and exact amounts across readers. Keep signed arithmetic checks independent of model output. Plan the Apple Intelligence image reader as the primary local candidate alongside this baseline. Compare on the same purchases, then on unseen purchases before promotion. Track reconciliation, exact line F1, unsupported amounts and tail latency separately.

## P35-02 · Shared recognition engine

ReceiptRecognitionEngine runs one caller-selected reader and checks cancellation before reading, after recognition and before publishing a review. Authorization and credential checks remain in the workspace. A failed local read never initiates a network request.

- Vision and PDF preserve parser bytes and original line geometry. The engine checks source references and compares decoded fields and issues with the extraction before creating a draft.
- Gemini retains its original response envelope. Other readers may provide bounded canonical JSON through the same model adapter. Neither format supplies invented OCR boxes. Default currency belongs to the editable draft only.
- ReceiptReading retains the checkpoint keys extraction and draft. Existing review and arithmetic gates still apply.

Simulator tests exercise fictional input and mock transports. Apple Intelligence inference and accuracy comparisons remain future work.

## P35-03 · Local photo preprocessing

After manual crop and rotation, the local photo reader inspects an oriented grayscale thumbnail up to 512 pixels on its long side. It estimates text slope from horizontal edge projections over ±10 degrees. Rotation requires at least 1 degree and a score gain above 20%. Uneven tile highlights trigger illumination correction. Weak edges trigger mild sharpening. These are heuristics and cannot recover missing text.

Vision receives transient upright pixels directly. Parsing uses straightened geometry. Both OCR passes map back through inverse deskew, then manual adjustments, for review against the original. Photos above 20 MP, expanded canvases above 22 MP, unsuitable previews and failed renders use the ordinary Vision input. PDF, cloud upload, manual region rereads and the P35-01 baseline harness keep their existing inputs.

Synthetic tests cover both tilt directions, dark and light paper, low contrast, bypasses and a rotated receipt through Vision and review. Real purchase accuracy and on-device latency remain unmeasured.

## P35-04 · Vision row geometry and detached prices

Clip observations at the image boundary before grouping. The original Vision string, confidence and observation ID remain intact. Use adjacent rows for mutual nearest-neighbor matching. A competing candidate within a quarter of a line height keeps the match unresolved.

An unfamiliar merchant can now have a detached price column when three consecutive pairs have consistent left and right edges, spacing and signed vertical offsets. A single loose price remains unresolved. Payment, summary and tax rows cannot establish a product column. Each merged row retains the original observations. Matching never uses a total or the equality of two prices.

The fictional regressions cover repeated prices, inverted observation order, positive and negative offsets, missing amounts, interrupted columns and clipped boxes. Vision still uses the first candidate. Character accuracy and real purchase recall have not been measured for this change.

## P35-05 · Item and adjustment semantics

The local review draft can omit a trailing multiplication or weight expression from a purchase name when the parsed quantity, unit price and printed extension agree in integer minor units. The parser description, SKU and OCR evidence remain available. Compact multiplication, decimal commas and common package sizes have separate regression cases. Missing extensions and conflicting weight units stay unresolved.

A separated minus can be joined to a single printed amount on explicitly labeled discount rows. Only explicit order, basket or subtotal discount and coupon labels assign subtotal scope automatically. Item references still require one unique matching product. Tax rows now include printed marker definitions and sales tax labels. Rates come from printed percentages. No tax is computed from the basket.

Coverage uses fictional rows and simulator review, import and split tests. This change has no live model dependency or measured real-world accuracy delta.

## P35-06 · Confidence and local correction

Photo import allows one extra local Vision pass with language correction for a single header one letter away from a supported long merchant name. Edit distance only triggers a reread. The second pass must independently identify the expected merchant, retain the currency and change no other observation text. Selection requires aligned boxes, confidence at least 0.75 without regression on the header, and identical parsed financial fields, dates, item order, source references and discount ownership. Both reads are retained. The existing 1.2-second first-pass gate, 20 MP pixel budget and 1.25-second retry deadline limit additional work. Broader retry triggers remain for evaluation only.

Review calls attention to a corrected merchant and linked amounts or inline summaries on Vision lines below 0.5 confidence. The initial warning survives an accepted merchant correction. These thresholds are heuristics, not calibrated probabilities. Advisories do not modify amounts, mark the source checked or waive reconciliation.

Fictional simulator fixtures verify policy decisions, fallback, cancellation and persistence. Real-world improvement, frequency of eligible headers and phone latency are unmeasured.

## P35-07 · On-device image understanding

Read on device and Quick capture use Vision first. For a photo with an unknown merchant, up to 500 observations and no conflicting merchant evidence, Sliplet can ask SystemLanguageModel.default to inspect a thumbnail of the prepared photo. It receives up to three candidate headings and twelve possible item-price pairs. No eligible choices means no generation. PDFs keep their existing path. The cloud reader is separate.

The generated schema contains only a heading number and pair numbers. The local parser offers only unused, mutually nearest fragments that are still unresolved. It reads each amount directly from the printed token and retains both observation IDs. No new total, currency, rate, discount or digit can be generated. Generation failures and responses without usable selections leave the Vision extraction in place. Selected fields receive source-linked review prompts. Cancellation prevents publication.

The simulator tests inject selections, failures and cancellation. A separate macOS smoke test using the actual model and one fictional receipt chose the correct heading and item pair and rejected a distractor using the total. This single result does not measure real purchase accuracy or iPhone latency.

## P35-09 · Local diagnostic replay

Run `python3 scripts/evaluate-backup.py --simulator <UDID> --smoke` for fictional data.
Replace `--smoke` with a local encrypted .slipleteval path for an explicitly authorized
development run. Enter the password in the Mac dialog. Keep the file outside Git.
Replay uses the original, default photo adjustments and the local reader. Labels enter
scoring only. Report checked and other finished records separately. Exact file deduplication
does not establish distinct purchases or held-out performance.

The simulator counts merchant gates, offered candidates, model requests and outcomes.
A missing candidate prevents selection. Before P35-10 an invalid pair could discard a valid merchant.
Rejection subtypes now count invalid choices even when others are accepted. A PDF can
bypass this reader. Model availability alone does not establish that a request was made.

Item matches consume a predicted line once. Independent name and amount hits are unordered
and cannot establish correct pairing. Miss diagnostics search reconstructed OCR rows for
alphanumeric name fragments and two-decimal price tokens. Repeated prices and substring
matches can overstate evidence. A date miss without a supported date candidate could reflect
OCR, layout or unsupported syntax. Never assign a total from token presence alone.

## P35-10 · Independent selection validation

When only merchant candidates are available, the on-device model receives a heading-only
request. Mixed requests still use a single call. Zero means no merchant. Out-of-range
indices are ignored and a repeated pair number is excluded entirely. Other valid choices
survive independently. A pair cannot reuse an assigned observation. Each applied choice
retains its review prompt and source references. The existing merchant eligibility gate,
date and total parsing, and manual review requirements are unchanged.

A model-selected merchant appears beside its printed heading in the correction view.
The user must choose or enter a name and apply it. Until then the merchant stays missing.
During simulator replay, merchantSuggested counts suggestions and pairApplied counts pairs.
A response with at least one usable choice counts once as applied. A nonempty response
with no usable choices counts as rejected. Acceptance does not establish correctness.

## P35-11 through P35-15 · Offline OCR comparison plan

**Decision** — Prototype PaddleOCR as an offline photo reader. Keep Vision as the default pending measured results. Move the proposed total/date and product pairing tasks to P35-13 and P35-14 so the comparison starts with one unchanged parser.

### P35-11 · Isolated iOS prototype

Start with [PaddleOCR's SwiftUI example](https://github.com/PaddlePaddle/PaddleOCR/blob/main/docs/version3.x/inference_deployment/cross_platform/ios_deployment.en.md) and its [model presets](https://github.com/PaddlePaddle/PaddleOCR/blob/main/deploy/ios_demo/scripts/fetch_ios_demo_models.sh). Run PP-OCRv6 small first and tiny as the size and latency alternative. The [language table](https://github.com/PaddlePaddle/PaddleOCR/blob/main/docs/version3.x/pipeline_usage/OCR.en.md) includes English, French and simplified/traditional Chinese. Test mixed scripts, accented text, decimal separators, faint thermal print and narrow prices explicitly. The [published detector and recognizer sizes](https://paddlepaddle.github.io/PaddleX/latest/en/pipeline_usage/tutorials/ocr_pipelines/OCR.html) sum to about 30 MB for small and 6.3 MB for tiny. Measure actual ONNX assets, dictionary and runtime separately.

- Pin upstream revision, runtime, weights and dictionary checksums. Review redistribution terms and third-party notices. Stage local assets at build time in an evaluation target only. Test with networking disabled. No production binary, share extension, wallet, account or cloud changes.
- Feed identical oriented and deskewed photo pixels to both engines. Implement detector, box postprocessing, rectified line crops and recognition decoding. Map quadrilaterals back to the original oriented image and convert to normalized lower-left boxes for ReceiptOCRLine. Carry unique source IDs, engine, model version and pass identity. Keep raw scores separate across engines. Preserve PDF embedded text handling.
- Verify fixture overlays under rotation, deskew and cropping. Confirm cancellation, background cleanup, bounded memory and no partial publication on failure. Run inference off the main thread. Require offline simulator smoke tests before device profiling.

**P35-11 simulator result** — The [reproducible experiment](../experiments/paddle/README.md) uses a disposable iOS test host with ONNX Runtime 1.24.3 CPU inference. On the iOS 27 iPhone 15 Pro simulator, small and tiny each returned six regions for one generated image. Each passed four tests covering mixed text and price tokens, original-coordinate geometry, cancellation before loading and simulated background notification. Both ran from cached assets. Network isolation, camera preprocessing, real receipt accuracy, physical-device speed, thermal behavior and peak memory remain unmeasured.

### P35-12 · Paired benchmark

Freeze the parser and preprocessing at the comparison commit. Use the same encrypted .slipleteval originals and scoring code for all arms. Disable Apple Intelligence and optional retries for the controlled OCR comparison. Report the current shipping workflow separately. Keep PDF results separate. Exclude drafts, deduplicate originals and group recaptures by purchase. Report checked and other finished labels separately. The existing 24 records are development data. Reserve fresh purchases before tuning.

- Compare Vision accurate, PP-OCRv6 small and tiny. Score exact merchant, date, subtotal and signed total with currency. Separate wrong values from omissions. Report item precision, recall and F1 with one-to-one duplicate matching, adjustment errors and paired wins/losses. Count failures. Inspect OCR evidence and row grouping separately. Corrected fields alone cannot measure full-page character error rate.
- Keep labels unavailable to readers. Report only aggregates. Pin OS, device, model and settings. Repeat for stability without increasing sample counts. On iPhone 15 Pro measure cold launch, warm median and p95, peak memory, app size delta, sustained batch heat and scrolling responsiveness. Compare ONNX Runtime CPU, XNNPACK and Core ML where supported and record CPU fallback. Simulator timings cannot establish device performance.

#### Simulator quality comparison

[Paired replay instructions](../experiments/paddle/README.md#paired-simulator-replay).
The iPhone 15 Pro simulator ran iOS 27.0 (24A434) with the parser and photo
preprocessing from d1fa235. All readers received the same prepared pixels.
The single Vision pass excludes optional retries and Apple Intelligence.
PP-OCRv6 small and tiny use matching detector and recognizer sizes on ONNX Runtime
1.24.3 CPU. The experiment leaves the production reader unchanged.

The encrypted export contributed 24 finished photos, 12 marked checked and 12 other
finished records. No PDF, draft or exact duplicate was excluded. Different photos
of one purchase may remain. These are development labels, with zero held-out examples.
No field score measures whole-page transcription accuracy. Repeat inference and
physical-device cost measurements are still outstanding.

All 72 reads completed. Merchant, date and total each have 12 reference values
per group. Total columns show correct / missing / wrong. Item columns show exact
matches / predicted / expected and micro precision / recall / F1 in percent.
Adjustment counts use kind and signed amount with one-to-one matching.

| Group | Reader | Merchant | Date | Subtotal | Total | Items | P / R / F1 | Adjustments matched / predicted / expected |
| --- | --- | ---: | ---: | --- | --- | --- | --- | --- |
| Checked | Vision | 3 | 8 | 4/10 | 4/6/2 | 42/65/96 | 64.6/43.8/52.2 | 5/5/14 |
| Checked | Small | 4 | 8 | 4/10 | 4/7/1 | 43/72/96 | 59.7/44.8/51.2 | 2/2/14 |
| Checked | Tiny | 5 | 7 | 4/10 | 4/7/1 | 35/68/96 | 51.5/36.5/42.7 | 2/2/14 |
| Other | Vision | 5 | 6 | 6/11 | 8/4/0 | 31/66/58 | 47.0/53.4/50.0 | 6/10/17 |
| Other | Small | 3 | 7 | 7/11 | 9/3/0 | 31/69/58 | 44.9/53.4/48.8 | 6/10/17 |
| Other | Tiny | 4 | 8 | 6/11 | 7/5/0 | 25/71/58 | 35.2/43.1/38.8 | 6/10/17 |

Against Vision, Small gained one correct total and lost none. Tiny gained none
and lost one. For the number of exact item pairs per photo, Small won 3 and
lost 3, Tiny won 1 and lost 6. Overall item F1 was 51.2% for Vision, 50.2%
for Small and 41.0% for Tiny. Independent item amount hits were 107, 115 and
108 out of 154. Missed pairs with both tokens on one reconstructed row numbered
19, 22 and 30. A matching amount appeared somewhere in 11 of 12 Vision total
misses, 8 of 11 Small misses and 8 of 13 Tiny misses. These are investigation
leads only. A matching token does not identify the total row.

Keep Vision as default. Prioritize total selection and dates, then test Small
as a selective second reader on fresh purchases. Earlier shipping-path replay
recorded 12 correct totals and 74 exact item pairs from 132 predictions.
That workflow allowed additional passes and is outside the controlled comparison.

### P35-13 · Totals and dates

P35-13 rescored the same encrypted OCR observations from each reader before and
after the parser change in one simulator session. The initial scores reproduced
P35-12. No original or per-receipt output is stored in Git.

- Date recognition now uses the length of the first component for year-first
  dates, validates consistent numeric separators, accepts abbreviated English
  month names in either order and skips explicit expiry and return deadlines.
  Slash dates retain the existing reviewable month-first draft. Competing
  dash readings and conflicting dates stay unresolved.
- Printed labels accept separated letters, a zero in TOTAL, explicit sale
  and amount-due labels, a label-ending dot and separate currency symbols.
  The monetary token must still be intact. Bare AMOUNT rows link to total
  review without supplying a total or becoming a product.
- The diagnostic counts for detached rows, metadata hits, label fragments and
  date shapes overlap. They do not validate a monetary association.

Each group contains 12 photos. Cells show correct dates and totals before
and after. The last two columns split the remaining errors after the change.

| Group | Reader | Dates | Totals | Date missing / wrong | Total missing / wrong |
| --- | --- | --- | --- | --- | --- |
| Checked | Vision | 8 → 8 | 4 → 4 | 1 / 3 | 6 / 2 |
| Checked | Small | 8 → 8 | 4 → 4 | 3 / 1 | 7 / 1 |
| Checked | Tiny | 7 → 7 | 4 → 4 | 5 / 0 | 7 / 1 |
| Other | Vision | 6 → 9 | 8 → 9 | 2 / 1 | 3 / 0 |
| Other | Small | 7 → 10 | 9 → 10 | 1 / 1 | 2 / 0 |
| Other | Tiny | 8 → 11 | 7 → 8 | 1 / 0 | 4 / 0 |

All net gains came from the other finished group. Exact item matches stayed
at 73, 74 and 60 respectively out of 154 reference items. Predicted counts
fell to 129, 140 and 138. Checked totals remain a priority for fresh validation.
The 24 development photos were used during tuning. No held-out or device
performance claim follows from this replay.

### P35-14 · Products and prices

Replayed the same frozen observations against d26bc80 and the revised parser.
Each reader saw 24 finished development photos, including 12 marked checked.
All 154 reference items participate in one-to-one normalized printed-name and
signed-price scoring. No held-out purchases or device benchmarks.

| Reader | Checked matches / 96 | Other matches / 58 | All matches | Predicted | Precision % | Recall % | F1 % |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Vision | 42 → 51 | 31 → 36 | 73 → 87 | 129 → 129 | 56.6 → 67.4 | 47.4 → 56.5 | 51.6 → 61.5 |
| Small | 43 → 52 | 31 → 36 | 74 → 88 | 140 → 140 | 52.9 → 62.9 | 48.1 → 57.1 | 50.3 → 59.9 |
| Tiny | 35 → 40 | 25 → 25 | 60 → 65 | 138 → 140 | 43.5 → 46.4 | 39.0 → 42.2 | 41.1 → 44.2 |

The paired development check lost zero previously matched reference items across
all three arms. Merchant, date, subtotal, total and adjustment match counts stayed
unchanged. Independent price hits stayed at 107 and 115 for Vision and Small.
Tiny rose from 108 to 110. Most gains came from separating names from column
metadata. No evidence here establishes better raw image transcription.

- Keep OCR boxes and IDs in the same horizontal order as the row text. Use
  repeated, aligned price boxes for single-letter flags. Preserve multi-letter
  suffixes in names. Removing those caused regressions during replay.
- Retain printed four-digit prefixes in source descriptions. Offer a separate
  SKU only with another distinct aligned code, excluding years and pack units.
- Pair detached prices before resolving SKU-led continuations. Two complete
  surrounding rows can establish the price column for an unfamiliar store.
  A first-line price needs an indented continuation and another aligned SKU.
  Synthetic tests cover both wrap directions, repeated prices and absent evidence.
- Diagnostic name fragments, adjacent price hits and wrapped strings can overlap.
  They are not proof of a correct pair. The controlled replay found few literal
  wrapped-name misses. Evaluate more of those layouts on new purchases.

### P35-15 · Decide the shipping path

**Keep Vision as the default.** None of the six hybrids improved exact items
or totals. Tiny is the better candidate for a follow-up targeting missing
headers. Avoid automatically running two full readers on every scan.

One paired simulator run used the same 24 exposed development photos as
P35-14, with 12 marked checked and no holdout. Each route covered all 24
without reader failures. This compares single-pass Vision and PaddleOCR
through the same parser and draft defaults, without AI assistance. Each
header count is out of 24. Items show exact name and amount matches out of
154 reference items, followed by the number predicted.

| Reader after Vision unless alone | Extra calls | Merchant | Date | Total correct / wrong / missing | Items matched / predicted | Median / mean / p95 ms |
|---|---:|---:|---:|---:|---:|---:|
| Vision alone | 0 | 8 | 17 | 13 / 2 / 9 | 87 / 129 | 761 / 751 / 854 |
| Small alone | 0 | 7 | 18 | 14 / 1 / 9 | 88 / 140 | 1767 / 1808 / 2600 |
| Tiny alone | 0 | 9 | 18 | 12 / 1 / 11 | 65 / 140 | 918 / 978 / 1108 |
| Small region | 7 | 8 | 17 | 13 / 2 / 9 | 87 / 130 | 818 / 858 / 1108 |
| Tiny region | 7 | 8 | 17 | 13 / 2 / 9 | 87 / 130 | 796 / 792 / 905 |
| Small selective full | 7 | 9 | 18 | 13 / 2 / 9 | 87 / 130 | 818 / 1276 / 2647 |
| Tiny selective full | 7 | 9 | 18 | 13 / 2 / 9 | 87 / 130 | 818 / 1018 / 1706 |
| Small always full | 24 | 11 | 18 | 13 / 2 / 9 | 87 / 130 | 2554 / 2560 / 3443 |
| Tiny always full | 24 | 13 | 18 | 13 / 2 / 9 | 87 / 130 | 1705 / 1729 / 1939 |

An unresolved total label or unpaired right-column price triggered one
reread on 3 checked and 4 other photos. Both selective full routes added
one correct merchant and one correct date in the checked group. Always
running Tiny added four checked merchants and one other versus Vision.
All hybrids produced one extra unmatched item in the other group. No
hybrid gained or lost an exact item or correct total on any photo.
Small alone gained one total in the other group, but lost exact item
matches on three photos and gained on two. Preserve disagreements for
review and never average conflicting amounts.

[Replay policies and timing](../experiments/paddle/README.md#p35-15-hybrid-policies)
use actual crop reads and shared full reads. Times sum serial reader calls
per photo on simulator CPU with fresh Paddle sessions. They exclude shared
preparation, crop creation, merging and UI. Tail estimates are noisy at
this sample size. No phone speed or generalization claim follows.

Before changing the default, freeze a missing-header trigger and compare
a header crop with selective full Tiny on fresh purchases. Verify source
links and wrong totals, then measure warm and cold latency, memory and
energy on device. Shipping requires separate approval.

### P35-16 · Apple Intelligence and Vision

Keep the expanded item experiment out of production. The same 24 previously
exposed development photos ran through all three routes on the iOS 27 simulator.
No held-out purchases, skipped photos or model failures. Each route predicted
129 items. Matching consumes one prediction per normalized printed name and
exact amount. Each route correctly filled 8 merchants, 17 dates and 13 totals
with two wrong totals and nine missing.

| Route | Model calls | Checked hits / 96 | Other hits / 58 | All hits / 154 | Median / mean / p95 ms |
|---|---:|---:|---:|---:|---:|
| Vision | 0 | 51 | 36 | 87 | 856 / 846 / 971 |
| Vision with existing image selection | 13 | 51 | 36 | 87 | 1359 / 1272 / 1847 |
| Vision with independent item selection | 19 | 46 | 33 | 79 | 1863 / 1720 / 2406 |

The existing policy offered item pairs on one photo and applied none. Of 11
merchant suggestions, two matched exactly after case and whitespace normalization
and three matched after removing punctuation and spaces. Suggestions remain
separate from filled fields.

The alternative ignores merchant eligibility and offers up to 12 neighboring
name and printed price combinations or continuations of existing products.
The model selects indices only. Shared sources and duplicates are rejected.
It changed 11 photos, gained exact matches on none and lost matches on six
(three per group). No additional items were recovered. Avoid joining adjacent
rows solely on model approval. Test better OCR evidence before revisiting this.

Run `python3 scripts/evaluate-backup.py --apple-comparison --simulator <UDID> --smoke`
or replace `--smoke` with the local encrypted evaluation archive. Check requested,
failed and applied events under each route. Each image shares one prepared
Vision pass with no adaptive retries. The two model policies alternate order
and use the original photo. Times combine shared OCR and each route through
draft construction, including extraction decoding for the existing policy.
They exclude shared image preparation, scoring, storage and UI. Timing is
repeated across groups. This single simulator run cannot predict phone latency.

### P35-17 · Vision scale and row alignment

Run `python3 scripts/evaluate-backup.py --vision-scales --simulator <UDID> --smoke`
or replace `--smoke` with a local encrypted evaluation archive. This experiment
uses the same prepared, oriented image as P35-16. Four Vision accurate reads
rotate starting order across photos. No language correction, AI or cloud calls.

- Vision uses the prepared page unchanged.
- Contrast removes saturation and applies 1.25 contrast.
- Reduced caps the long edge at 1800 pixels with Lanczos resampling.
- Tiles reads the top and bottom 60% separately, maps their boxes to page
  coordinates and chooses a seam near the middle with maximum clearance from
  both sets of text boxes. A dense seam can still split or duplicate a row.
- Each read is also parsed with residual slope correction. At least three
  rows with widely separated fragments and two-thirds agreement are required.
  Only temporary parser coordinates change. Raw IDs, text and boxes survive.

Time includes rendering specific to the route, Vision and draft parsing. It
excludes common image preparation, scoring and storage. Each row variant
reuses the same measured OCR time. Use one set of timings across both groups.

One paired simulator replay covered all 24 exposed development photos with
zero failures and no holdout. Item matches require normalized printed name
and exact amount, consumed once. Checked and other groups contain 96 and 58
reference items respectively. Times are milliseconds across all 24 photos.

| Input | Merchants | Dates | Totals correct / wrong / missing | Matches checked + other | Predicted | Mean / median / p95 |
|---|---:|---:|---:|---:|---:|---:|
| vision | 8 | 17 | 13 / 2 / 9 | 51 + 36 = 87 | 129 | 764 / 763 / 957 |
| vision-rows | 8 | 17 | 13 / 2 / 9 | 51 + 36 = 87 | 129 | 763 / 763 / 955 |
| contrast | 10 | 17 | 12 / 2 / 10 | 55 + 36 = 91 | 130 | 795 / 783 / 966 |
| contrast-rows | 10 | 17 | 12 / 2 / 10 | 55 + 36 = 91 | 130 | 794 / 783 / 963 |
| reduced | 8 | 16 | 13 / 3 / 8 | 53 + 35 = 88 | 129 | 781 / 771 / 901 |
| reduced-rows | 8 | 16 | 13 / 3 / 8 | 53 + 35 = 88 | 129 | 781 / 771 / 906 |
| tiles | 13 | 20 | 13 / 2 / 9 | 49 + 36 = 85 | 135 | 1270 / 1277 / 1467 |
| tiles-rows | 13 | 20 | 13 / 2 / 9 | 49 + 36 = 85 | 136 | 1271 / 1277 / 1467 |

Keep the current default. Contrast gained four exact matches, all net gains
in the checked group. Five photos improved and two regressed on items.
It also lost one correct total. Reduced added a wrong total. Tiling improved
merchant and date counts, but gained one correct total and lost another,
with lower item recall and 506 ms more mean time. Row alignment activated on
four to six photos per input without improving exact hits.

A higher priority is total localization. On 10 of 11 baseline misses, a
numeric token matching the expected amount was already present somewhere
in OCR. None matched on a parser-recognized total row. Token presence can
reflect tender, repeats or unrelated rows. Test label and geometry association
without using reference amounts for routing or overwriting conflicting money.
Require new purchases and device timing before promotion.

### P35-18 · Total localization

Run `python3 scripts/evaluate-backup.py --total-comparison --simulator <UDID> --smoke`
or substitute the local encrypted archive for `--smoke`. Both parsers receive
the same prepared Vision observations. Alternate parsing order across photos.
The after route records changed totals by status (correct, missing or wrong)
and preserves exact item, subtotal and adjustment counters for regression checks.
Times include the same OCR call plus the individual parser and draft work.

The candidate recognizes additional explicit sale labels and checks isolated
centered amounts directly below their heading. It preserves raw observations
and does not create digits, infer a total from arithmetic or promote a bare
payment amount. Existing conflict checks apply after grouping. A separate right-column pass tests a unique nearby amount, including a
detached currency symbol. A single disagreeing card line can trigger a review
flag. It cannot replace a total.

**Decision** Retain the existing parser. One simulator Vision pass supplied
the same 24 development photos to both routes. No holdout. Candidate refinements
used aggregate diagnostics from this set. The temporary encrypted observation
cache was removed at session end.

| Group | Correct / wrong / missing before | After | Exact items before and after | Card flags on wrong / correct totals |
|---|---:|---:|---:|---:|
| Checked | 4 / 2 / 6 | 4 / 2 / 6 | 51 / 96 | 2 / 2 |
| Other finished | 9 / 0 / 3 | 9 / 0 / 3 | 36 / 58 | 0 / 1 |
| All | 13 / 2 / 9 | 13 / 2 / 9 | 87 / 154 | 2 / 3 |

No individual total changed. Both routes predicted 129 items with no
per-photo gains or losses in exact count. Frozen replay measured parsing
and draft creation only, excluding OCR. Mean was 92 ms for both, median
89 vs 91 ms and p95 145 vs 147 ms. The command above includes shared OCR,
so its absolute timings differ from this frozen replay.

Both incorrect totals triggered review, but three correct totals also
triggered it. Tips and split payments can legitimately disagree with a
card charge. Do not automatically substitute tender or expose this prompt
by default. Evaluate targeted rereading of the printed total line before
relaxing geometric or monetary checks.

### Local plaintext evaluation copy

For an authorized development export, run
`python3 scripts/evaluate-backup.py --simulator <UDID> --make-local-copy <file.slipleteval>`
and enter the export password in the Mac dialog once. Use the same archive
path with any comparison in that script on subsequent runs. The script looks
up the plaintext copy by SHA-256 of the encrypted export. A new export needs
its own explicit conversion. A .slipletplain path also works directly.

The simulator verifies the encrypted frames and each original asset digest
before publication. The copy contains original media and reviewed labels in
plaintext, no saved password. Anyone able to read files as this Mac user can
read it. Keep the copy out of source control and sharing. To remove it, delete
the matching .slipletplain file from
`~/Library/Application Support/SlipletEvaluation/`. The encrypted original
remains usable. Wallet storage and production backup import stay unchanged.

Use `--make-local-copy --smoke` with the simulator argument to test the
round trip with fictional data without creating a persistent copy.

### P35-19 · High-resolution total rereads

Run `python3 scripts/evaluate-backup.py --total-regions --simulator <UDID> <local.slipletplain>`
or replace the file with `--smoke`. All policies share one prepared Vision
pass and baseline draft per image. Reference labels enter scoring only.

- Original and contrast target a missing total using a printed total, subtotal
  or payment row to position a 9–26% band. Contrast desaturates and applies
  1.25 contrast. Review variants additionally reread a disagreement with
  the first qualifying non-cash payment or amount row.
- Footer independently reads a wider 55% band for missing totals even
  without a heading. It shifts upward for high labels. Competing total
  headings suppress rereading.
- Each crop starts from original oriented pixels with deskew, before full-page
  downsampling. Lanczos scaling targets up to 2x with width and area caps of
  4096 pixels and 8 MP. Resampling cannot restore lost print detail.
- Accept only one explicit, aligned total row with clear syntax and matching
  draft currency. Keep original-coordinate evidence for the candidate in memory.
  No inferred amounts, tender substitution or overwriting existing totals.
  A conflicting alternative is diagnostic only.

Timing sums shared Vision OCR and draft parsing with routing and the measured
crop work for that policy. It excludes shared page preparation, scoring, UI
and storage. Review and missing-only policies reuse the same crop read.
Aggregate timings cover all 24 photos, including skipped rereads.

**Keep the single Vision pass.** On 24 previously exposed development photos
all six routes had 13 correct, 2 wrong and 9 missing totals. The checked
group had 4 correct of 12 and the other finished group had 9 of 12.
Exact item matches stayed at 87 of 154. No held-out or phone measurements.

| Simulator policy | Extra reads | Mean ms | Median ms | p95 ms |
|---|---:|---:|---:|---:|
| vision | 0 | 848 | 848 | 1008 |
| original | 5 | 938 | 892 | 1268 |
| contrast | 5 | 939 | 892 | 1272 |
| footer | 9 | 1102 | 971 | 1544 |
| original-review | 10 | 1021 | 958 | 1430 |
| contrast-review | 10 | 1019 | 958 | 1411 |

The first narrow comparison covered five missing totals. The table is from
a second paired run including the wide control, which covered all nine.
All calls completed. No missing case produced an eligible candidate in any
route. This does not distinguish unreadable print from candidate rejection.
Contrast review produced one conflicting alternative that was wrong against
the reference. It was not applied. Before trying further OCR variants, audit
whether a printed total exists and which verification step rejects it.

### P35-20 · Failed total audit

Run `python3 scripts/evaluate-backup.py --audit-totals --simulator <UDID> <local.slipletplain>`.
The simulator reruns the P35-19 baseline, then audits only incorrect and
missing totals. This is a retrospective audit on 24 exposed development
photos. Corrected values select failures and score observations. They are
never sent to Vision, the routing rules or the independent on-device image
check. No app behavior changed.

The audit map counts anonymous patterns. Its fields in order are outcome,
prepared rows, raw oriented rows, narrow crop, contrast crop, wide crop and
image check. A token hit means equal minor units at two decimal places.
It need not be a sale total. The crop suffix +token means an individual OCR
fragment contains that value. The row checks instead use grouped text.
The raw image pass skips preprocessing. The independent Apple image check
sees an oriented thumbnail and no OCR text. Its output is a hint only.
No images, values, OCR strings, hashes or account identifiers enter this report.

Baseline reproduced 13 correct, 9 missing and 2 incorrect. The checked
group had 6 misses and 2 errors, the other finished group 3 misses.
The raw and prepared reads both had a matching token on 10 of 11 failures,
zero on an explicit total row and two adjacent to one. Switching off
preprocessing alone did not resolve those associations.

Each row below represents one failure, sorted by evidence, not archive order.
The last column compares the independent image read with the reference.

| Case | Prepared evidence | First wide rejection or narrow result for wrong totals | Image check |
|---|---|---|---|
| M1 | Adjacent matching value | Label without price | Different |
| M2 | Adjacent matching value | Label without price | Match |
| M3 | Match on AMOUNT row | Label without price | Different |
| M4 | Match on AMOUNT, payment and other rows | Label without price | Match |
| M5 | AMOUNT and other matches, no total label | No label | Different |
| M6 | Label but no matching token | No label | Different |
| M7 | Other match, no total label | Multiple labels | Different |
| M8 | Other match, no total label | No label | Different |
| M9 | Other match, no total label | No label | Match |
| W1 | Payment and other matches | Narrow lacked price, contrast returned an incorrect value | Match, possible payment slip |
| W2 | Payment match only | Both narrow reads returned an incorrect value | Different |

For M1–M4, all wide crops contained the matching token but the recognized
total row lacked a parseable price. Both narrow variants failed at the same
check. Only M1 and M2 show direct adjacency on the baseline. M3 and M4
illustrate why a transaction amount cannot be promoted automatically.
For M5–M9, narrow routing skipped four and found no label on M6. M7's
wide crop recovered conflicting label candidates, not a unique total.
No wide miss reached the currency or displacement check. No additional
correct total was discarded by either of those later checks.

The image check matched 4 of 11 and suggested a possible payment slip in
one case. It flagged no obscured images. This does not prove complete
photos, OCR character errors, document type or reference accuracy. In
particular M6 remains unresolved. No manual visual verification or held-out
accuracy claim is implied.

Next test label-to-price geometry on M1 and M2 with competing neighboring
rows as negative controls. Keep payment-only evidence reviewable and retain
the 13 correct totals as regression controls. Separate wrong-token cases
from absent labels before changing thresholds.

### P35-21 · Tilted total pairing

Run `python3 scripts/evaluate-backup.py --total-geometry --simulator <UDID> <local-archive>`.
Alternate the two parsers on the same prepared Vision observations. The new
path breaks a vertical tie only for an unclaimed standalone price immediately
above an explicit total. Three preceding label and price pairs must show
consistent column edges and vertical offsets. A preceding tip needs its own
amount box and tax context. Never detach an already labeled payment or item.
Keep original observations and source IDs. Normal review still applies.

| Development group | Correct / wrong / missing before | After |
|---|---:|---:|
| Checked | 4 / 2 / 6 | 5 / 2 / 5 |
| Other finished | 9 / 0 / 3 | 9 / 0 / 3 |
| All | 13 / 2 / 9 | 14 / 2 / 8 |

Enable this narrow fallback. One missing total became correct, with zero
losses. The other adjacency included a price already grouped with another
label. Exact items stayed at 87/154 with 129 predictions and no per-photo
wins or losses. Correct subtotals stayed at 10 and matched adjustments at 11.
The initial variant excluding all tip context recovered nothing.

One paired iPhone 15 Pro simulator run on iOS 27.0, shared OCR time plus
parser and draft, in ms per photo (before → after). Mean 853 → 853, median
865 → 864, p95 1003 → 1004. No extra OCR. These 24 exposed development
photos informed the rule. No holdout or physical device measurement.

### P35-22 · Cloud provider selection

Local OCR tuning is paused. Settings → AI recognition now selects Gemini,
OpenAI (GPT-5 mini via Chat Completions) or Claude (Haiku 4.5 via Messages).
Each uses its own API key, verification record, privacy choice and enable
switch. Existing Gemini preferences and Keychain entries retain their names.
A fictional image verifies a replacement key before saving it. Each real
upload requires a separate preview and confirmation. Switching providers
does not resend a photo or run a fallback. No account login or arbitrary
endpoint is configured here.

Gemini keeps its historical response envelope. Other providers return a
single completed JSON object to the existing structured reader with provider
and model provenance. The same local review rules apply. Offline protocol
tests cover request authentication, image payloads, truncated responses,
key isolation and restoring the selected connection. Real accounts,
billing, live latency and cloud recognition quality remain unverified.

### P35-23 · Custom Chat Completions

Settings → AI recognition → Custom accepts one HTTPS endpoint, a vision
model ID and a Bearer API key. A bare host becomes /v1/chat/completions.
A base path such as /api/v1 gets /chat/completions appended. Full chat
endpoints are accepted as entered, ignoring a trailing slash. The form
shows the resulting URL before verification. URL credentials, query strings,
fragments and redirects are rejected.

The custom request uses model, messages with text and a base64 image URL,
and max_tokens. The server must return a single completed Chat Completions
choice with JSON text. No Responses API, text-only model or streaming support.
Use a server you trust with both the key and receipt contents.

The verified endpoint and model live with the key in a dedicated Keychain
entry. Editing requires re-entering a key. Failed verification leaves the
existing connection intact. Successful replacement resets consent. The
preview shows the actual endpoint. Extraction records the host and model ID.
Testing uses synthetic inputs only, without a live third-party server.

### P35-24 · Photo reader preferences and model discovery

Settings → AI recognition separates the default photo reader from the
provider being managed. On device is initially primary. Selecting an enabled
provider makes the cloud action primary on the photo check screen, with a
local option alongside it. An unavailable default falls back to local.
Quick capture and PDFs keep their existing behavior. A photo override does
not change the saved model or default. Switching resets upload consent.
The flattened image still requires an explicit upload action.

Verification now requests a model list afterwards, without sending receipt
data. Manage → Change model supports search and refresh. The list uses one
bounded response (up to 1 MiB), so paginated or restricted servers can omit
models. The custom server uses the sibling models path. Presets and saved
models remain available if discovery fails. Server listings cannot guarantee
image support. A new model must pass the fictional image test and be enabled
before use. Fast switching is restricted to verified choices for the same
credential. A key replacement clears that history. The simulator checks use
fictional data, not live model quality or account access.

### P35-25 · API connection check

Scope is connectivity only. Test connection sends a generated 128 × 128
PNG with a black square to the selected model. No saved or pending receipt
is used. The API may charge for this request. A successful HTTP response
must include a completed, nonempty text reply in the provider's protocol.
No merchant, amount, line item or exact phrase is scored. The check does
not establish whether a server actually inspected the pixels or can read
receipts accurately. Real receipt imports still require structured results,
separate upload consent and review. No live provider comparison is planned.

## Phase 35B · On-device receipt understanding

Keep single-pass Vision text and the current parser as controls. Identify the
first point at which each item or total becomes unrecoverable. Optimize for
fewer corrections without new unsupported amounts. Simulator first, offline
only. Preserve original evidence, review, exact minor-unit reconciliation
and the opt-in cloud features of P35-22 through P35-25.

### Decisions after P35-27

- P35-26 rejected document tables as the default. P35-27 text generation
  recovered 9 exact items versus 87 from the same Vision lines and produced
  10 wrong totals versus 2. Close the open-ended generation experiments.
  Combined image and text and OCRTool were not tested and are deferred.
  Existing production Apple selection already uses candidate IDs. Leave it
  unchanged. Do not let a model author money, dates or SKUs.
- [Apple's web documentation](https://developer.apple.com/documentation/vision/vnrecognizetextrequest/minimumtextheight)
  lists 1/32. With the iOS 27.3 SDK and iOS 27.0 Simulator the configured
  VNRecognizeTextRequest (.accurate, revision 3, correction off) returned
  minimumTextHeight 0.0, matching VNRecognizeTextRequest.h. The separate
  RecognizeDocumentsRequest returned 0.03125. Log actual settings on every
  run. Do not assume a lower threshold is available or that every internal
  preprocessing step preserves full resolution.
- The evaluation helper preparePixels caps the long edge at 4096. The
  identity photo adjustment passes through the original. Manual edits have
  a separate 4096 cap. Measure actual raster dimensions before assigning blame.
  P35-17 two overlapping reads improved merchants 8 to 13 and dates 17 to
  20 but reduced item hits 87 to 85 and raised mean time 764 to 1270 ms.
  P35-19 found no benefit from broad total rereads. Target demonstrated misses.
- [AFM availability](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models)
  varies. The M5 Pro simulator probe returned coreAdvanced3 and 8192 tokens.
  Any resolver comparison must record the actual variant. Keep device claims separate.

### Revised tasks

| ID | Scope | Exit criterion |
| --- | --- | --- |
| P35-26 | Completed. Compare text and document Vision. | Keep text Vision. |
| P35-27 | Completed for photo-only and OCR-only generation. | Keep both out of production. Combined input deferred. |
| P35-28 | Completed. Trace the 24-photo baseline from original dimensions through OCR, rows, candidates, field selection and validation. Reuse the simulator runner and scorer. | Reproduce the frozen baseline or explain drift. Account for misses, duplicates, wrong amounts and unresolved causes. No tuning. |
| P35-29 | Isolate text, layout and parsing errors on a verified subset. Replay manually transcribed rows and boxes through the parser. Read verified single-line crops from originals. | Report OCR misses separately from wrong grouping and rejected candidates. Count alignment failures. |
| P35-30 | Compare production pixels with the capped replay, then vary one factor at a time on confirmed small-text failures. Test two, four or adaptive overlapping tiles and targeted original-resolution crops only where justified. | Recover printed values and improve final pairs without new wrong totals, seam losses or duplicate items. Measure p95 and memory. Skip broad rereads if layout dominates. |
| P35-31 | Build source-linked token and row relationships over the winning observations. Preserve raw strings, IDs, boxes, confidence, transforms and competing candidates. | Reproject to the original and replay without OCR. Preserve repeated purchases and prevent one price from serving two items. |
| P35-32 | Match names, quantities, units, extensions and discounts using local columns, baseline offsets and neighboring rows. | Improve exact item pairs and relation F1 on annotated examples. Inspect gains and losses on all 24. |
| P35-33 | Separate total, payment, tax, subtotal and discount candidates. Resolve currency separately from numeric values. | Report explicit, suggested and unknown currency separately. A dollar sign or locale alone cannot confirm currency. Arithmetic flags conflicts and never manufactures a value. |
| P35-34 | Improve review with linked crops and alternatives. Test an optional local ID-only resolver only for remaining, measurable ambiguities. | Compare with deterministic selection on identical candidates. Reject unsupported IDs and preserve abstention, cancellation and manual edits. Skip inference if it adds no benefit. |
| P35-35 | Freeze the policy. Test new purchases and report unseen merchant layouts separately. | Compare correction effort, numeric errors, coverage, cold and warm latency and peak memory. No release claims from simulator alone. |

### Diagnostic protocol

Keep raw stage snapshots opt-in, local, protected and outside Git. Store transforms
and source IDs so frozen observations can be replayed. Never feed correction labels
to ordinary recognition. Compare field-level numeric and strict currency matches,
wrong versus missing totals, exact name and amount pairs, unsupported money and
per-photo gains and losses. Separate candidate absence, misassociation, validation
rejection, uncertain reference and multiple plausible causes. A matching price
elsewhere is not proof of the right item. Check text height settings, languages,
orientation and actual input dimensions. Retain Chinese support. Test language
correction independently of resizing.

The 24 records are a fixed regression set, excluded from training. Final fields
are not token or box annotations. Use verified transcription and boxes for the
manual parser control (O0) and line crops (O5). Swap text or geometry separately
only for aligned observations. Compute digit CER, box recall and relationship F1
only where corresponding references exist. Report annotated coverage and leave
unknowns unscored. Compare full OCR and parser replay on identical inputs.
A crop gain alone does not justify global tiling.

Revisit PaddleOCR only if verified crops expose recurring Vision read errors.
Use identical pixels, record actual detector resize, and separate recognition
from detection. No model download or packaging in this plan. Defer specialist
training until the graph leaves a repeatable classification or linking gap.
Collect independent source-linked examples with merchant-disjoint validation
before considering a small classifier. Dataset sizes and launch targets are
planning hypotheses. Do not send private examples to external teachers.

### Evidence and promotion

P35-21 recorded 14 correct, 2 wrong and 8 missing totals, with 87 exact items
among 129 predictions and 154 references. Its 853 ms simulator mean excludes
preparation and UI. Rebaseline end to end. The 24 exposed photos are regression
data only. Separate checked and other finished references.

Alternate paired runs, count failures and abstentions, and inspect individual losses.
Track merchant, date, tax and total accuracy, item precision and recall, fully correct
receipts, edits, median and p95 time to editable draft, memory and model context usage.
Record OS, model variant, calls and timeouts. Keep private data local.
Reject new wrong totals and unsupported money. Require better correctness or fewer
edits without unexplained tail latency regressions. Test cancellation, manual edits
and offline behavior. Recheck after model or OS changes.

### P35-26 · Vision document comparison

Run `python3 scripts/evaluate-backup.py --documents --simulator <UDID> --smoke`,
then replace `--smoke` with a local evaluation archive. No cloud requests.
Simulator only, iOS 27.0, M5 Pro. All 24 previously exposed development
photos completed, including 12 marked checked and 12 other finished photos.
No held-out purchases. Receipt-level labels support field and item comparisons,
not a character error rate.

Alternate the first two requests per photo on identical prepared pixels
(long edge capped at 4096). Use English, French and both Chinese scripts,
one candidate, no language correction or automatic language detection.
Disable barcode detection. Feed both line arrays into the same parser and
draft builder. The third route reuses the document read. Shift vertical centers
to the row median only for unambiguous single-line cells mapping to distinct
observations. Keep the original text, IDs and evidence boxes. Missing or
ambiguous tables retain ordinary document lines.

| Route | Merchant /24 | Date /24 | Total correct | Wrong | Missing | Item hits /154 | Predicted | F1 % | Mean ms | Median ms | p95 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| vision | 8 | 17 | 14 | 2 | 8 | 87 | 129 | 61.5 | 808 | 794 | 991 |
| document | 8 | 15 | 12 | 3 | 9 | 74 | 128 | 52.5 | 880 | 872 | 1061 |
| document-rows | 8 | 15 | 11 | 3 | 10 | 74 | 129 | 52.3 | 880 | 870 | 1063 |
| production | 8 | 17 | 14 | 2 | 8 | 88 | 130 | 62.0 | 1579 | 1656 | 2528 |

Items match normalized printed name and exact amount one to one. The first
three times cover recognition through draft construction, excluding shared
preparation and scoring. Document timings each include the same OCR cost.
Production runs separately on the original decoded image, including preparation,
optional merchant retry, local Apple selection when eligible and evidence mapping.
All timings exclude UI, storage and human review. Tail estimates are noisy.
No device, energy or release claims.

| Route | Checked totals /12 | Other totals /12 | Checked items /96 | Other items /58 | Photos gaining / losing item hits vs text | Photos gaining / losing correct total vs text |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| vision | 5 | 9 | 51 | 36 | 0 / 0 | 0 / 0 |
| document | 4 | 8 | 44 | 30 | 2 / 6 | 0 / 2 |
| document-rows | 3 | 8 | 44 | 30 | 2 / 6 | 0 / 3 |
| production | 5 | 9 | 52 | 36 | 1 / 0 | 0 / 0 |

Document Vision reported tables on 8 photos. Hints covered 75 rows
across 8 photos. Among 2 photos with both Han and Latin
characters in reference item names, exact item hits out of 10 were
0 (text), 0 (document) and 0 (hints).
This reference-based subset cannot measure language coverage generally.

Two exploratory runs leaving document language detection at its default
produced 74 exact items for both document routes and 13 and 12 correct totals
respectively. Text Vision reached 87 items and 14 totals in both runs.

Keep the production reader. Use text Vision as the P35-27 control. With matched
settings both document variants were slower, missed more exact items and
introduced an additional wrong total. This tests one conservative use of
table hints with the existing parser. It does not establish that all table
parsers or document recognition on other layouts would regress.

### P35-27 · Original photo only

Run `python3 scripts/evaluate-backup.py --direct-photo --simulator <UDID> <local-archive>`.
AFM 3 Core Advanced, iOS 27 Simulator, one fresh session per original oriented
photo, greedy guided output, 4096 response tokens. No OCR input, tools, image
preprocessing by the app, cloud, corrections or retries. Missing currency defaults
to CAD. Printed amounts use two decimals. No line evidence is fabricated.
A fictional scoring test verifies known merchant, date, amount and item matches.

24 exposed development photos. 1 failed, 7 exact merchants, 0 exact dates,
0 correct totals, 23 wrong, 1 missing including failures. Six name-only
matches and 0 exact items from 83 predictions against 154 references.
Mean / median / p95 10441 / 2564 / 6359 ms including failures, decoding,
generation and field conversion. No timing attribution to individual errors.
No raw model output retained. Reject this direct path. Cause undetermined.
No text or combined experiments, no device or held-out validation.

#### P35-27 diagnostic follow-up

A temporary local Simulator probe matched all 24 image digests. Two fictional
images with different printed answers returned both sets of fields correctly.
The original-photo structured replay with the same prompt and 4096 token cap
returned 23 responses and 83 items. All 23 effective currency codes differed
from the references. Five totals matched numerically but failed strict currency
equality. Eight outputs repeated the prompt's example total. This suggests
anchoring, without proving causality. Exact dates remained zero.

In a separate total-only prompt, five of 24 matched numerically. Among the
21 images requiring EXIF rotation, the same question matched five using
orientation metadata and nine after rendering upright pixels. This includes
a rendering change and does not measure full structured extraction. Preserve
strict scoring alongside numeric diagnostics. Test upright pixels and removal
of example values independently before attributing other errors to the model.

#### Upright original photos without an amount example

The simulator-only `--direct-photo` path now renders non-upright EXIF orientations
at native resolution and removes the example price. These changes were tested
together. The strict scorer remains unchanged. After generation a diagnostic
rescores numeric amounts using the reference two-decimal currency for comparison
only. The same printed-name matcher consumes duplicates once. A synthetic
wrong-currency case checks the separation. No reference enters the prompt.

All 24 development photos returned structured results. Merchant 12/24, date
3/24. Explicit currency matched on 6, differed on
18 and was absent on 0. Total numeric
hits 8/24 versus 5 in the previous diagnostic. Strict totals
2 correct, 21 wrong, 1 missing. Of 135 predicted and 154 reference items,
2 matched name and numeric amount, 0 also matched currency.
Mean / median / p95 4302 / 2911 / 11408 ms including orientation rendering.
The earlier mean included one failed call. Timing is a single simulator run.
Keep the existing production reader. No OCR input or hybrid experiment.

#### P35-27 Vision text and coordinates only

Run `python3 scripts/evaluate-backup.py --vision-text-model --simulator <UDID> <local-archive>`.
The simulator compares the existing parser with AFM 3 Core Advanced using
the same single-pass Vision observations on each prepared photo. The model
sees numbered strings and normalized left and vertical center coordinates.
No image attachment, reference, tool or network. Same structured output,
greedy decoding and 4096 response token limit as direct extraction.
All 24 development photos completed on both routes. No holdout.

| Route | Merchant | Date | Total correct | Wrong | Missing | Exact items /154 | Predicted | F1 % | Mean ms | Median ms | p95 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| vision | 8 | 17 | 14 | 2 | 8 | 87 | 129 | 61.5 | 1283 | 1278 | 1459 |
| text | 11 | 16 | 14 | 10 | 0 | 9 | 97 | 7.2 | 4733 | 4090 | 7350 |

Both times include shared image preparation, PNG rendering and OCR plus
each route's own field construction. Exclude scoring, persistence and UI.
Do not compare directly to the earlier timing without shared preparation.

Model currency matched on 22 photos. Ignoring currency recovered one more
total (15/24) and no additional exact items (9/154). The model gained four
correct totals and lost four. Exact item counts improved on two photos and
fell on eleven. On 34 predicted items the amount was absent from the set
of monetary tokens parsed from Vision rows. This check cannot distinguish
OCR or tokenization errors from invented values. Presence does not prove
a correct pairing. Reject unrestricted text extraction. Keep production
unchanged. Combined image plus text remains untested.

### P35-28 · Stage trace

Run `python3 scripts/evaluate-backup.py --trace-stages --simulator <UDID> --smoke`,
then replace `--smoke` with a local evaluation archive. The simulator reuses the
P35-27 Vision control. No AFM, network, retry, manual correction or production
change. Raw observations and candidate rows stay transient. Only aggregate
counters leave staging. The scorer checks one-to-one pair matches, partitions
all references and surplus predictions and checks source ID conservation.
Fictional tests cover repeated references, detached prices and lost source IDs.

Two runs agreed on shared scores and evidence counts. All 24 exposed development
photos completed, split into 12 checked and 12 other finished. No holdout.
21 needed orientation handling and 22 had an enhanced raster. None hit the
4096 long-edge cap. Average input and OCR long edge 4032 pixels. Revision 3
returned 1461 observations with boxes and confidence. The initial 872 rows
became 870 interpretation rows. All prepared boxes passed inverse mapping.
This checks valid geometry, not human-verified localization.

| Outcome | Checked | Other | All |
| --- | ---: | ---: | ---: |
| Exact product pairs | 51 | 36 | 87 |
| Price found, compact name absent | 21 | 13 | 34 |
| Both found on separate rows | 15 | 7 | 22 |
| Both on one row without an exact output | 3 | 2 | 5 |
| Name only | 2 | 0 | 2 |
| Neither found | 4 | 0 | 4 |
| Reference items | 96 | 58 | 154 |
| Unmatched predictions | 13 | 29 | 42 |

Names use uppercase alphanumeric substring search for diagnosis only.
Amounts are printed monetary tokens in minor units. Searching the whole
receipt can find unrelated prices, taxes or repeated products. Five repeated
reference pairs were retained. On 16 misses the price occurred on multiple
interpretation rows. Only 10 of the 22 separate cases had one matching
name row and one matching price row adjacent. Even these need visual checks.
Of 129 predictions, 107 matched reference amounts one-to-one without names,
including the 87 strict pairs. This leaves 20 more same-value possibilities
and 22 surplus amounts. The 42 unmatched predictions are not proof of inventions.

Of 10 strict total misses (2 wrong, 8 missing), five had a matching value
away from a recognized total label, four had a matching value without a
recognized total label, and one lacked a matching token. No missed amount
was a clear matching candidate on an interpreted total row. Never promote
a payment by equality. Draft conversion changed no product IDs, prices or
totals. Structural validation passed on all drafts. Only two had zero
reconciliation difference. Default CAD was used on 19, so strict agreement
alone does not demonstrate currency recognition.

Merchant matches were 8/24. Of the 16 misses, 12 compact names appeared
in grouped text and eight in suggested headings. Dates matched on 17/24.
The independent settings probe reported minimum height 0.0, automatic
language detection off and en-US, fr-FR, zh-Hans, zh-Hant. Mean / median /
p95 were 1283 / 1279 / 1474 ms on the second iOS 27 simulator run,
from image decode through draft construction, excluding tracing and scoring.

Next verify missing names, unique adjacent pairs and ambiguous repeated
prices with manually checked line crops and parser controls. No conclusions
about character accuracy or ground-truth relationships without those labels.

## P35-29 · Line controls

Run the simulator evaluation with `--line-controls` instead of `--trace-stages`.
Add `--verified-lines <private-file>` for the manual subset. Each entry in
the JSON array has the image digest `sha256` in base64 and ordered `parts`
with literal `text` and a normalized upright lower-left `box` (x, y, width,
height). Put the line price last. Keep this file beside the private local
export, outside Git. Only counts and timing summaries leave the runner.

Two iOS 27 simulator replays of all 24 development photos reproduced 87/154
strict pairs and 14/24 totals. The second baseline median and p95 were
1287 and 1469 ms per photo. The controls never change that draft.

| Same reference subset | Full page | Isolated grouped row | Original band OCR then parser |
| --- | ---: | ---: | ---: |
| Checked, 70 | 40 | 33 | 26 |
| Other finished, 35 | 24 | 17 | 14 |
| Combined, 105 | 64 | 50 | 40 |

The automatic probe uses the expected amount to find one unique raw OCR
occurrence. It excludes 32 repeated references, 13 ambiguous observations
and 4 absent amounts. It cannot estimate price recall or establish identity.
Expand the anchor vertically by 30% per side across the page, undo deskew,
then read the enclosing upright original rectangle without language correction.
Of 105 bands, 47 yielded multiple rows and 2 yielded none. The amount
reappeared in 95. Of 41 baseline misses, 3 matched after cropping (2 on
single-row reads). Of 64 baseline hits, 27 were lost. Isolating the existing
grouped row alone lost 14 and gained none, so loss of context matters too.
Median and p95 were 292 and 333 ms per additional OCR call excluding crop
rendering. Synthetic aligned columns using corrected names and amounts
matched 151/154. This measures parser compatibility with simplified input.

### Manual subset

Inspect separated, shuffled glyphs and column spans from one checked photo.
Four lines agreed with the saved descriptions and prices. Exclude one
disputed character on a fifth line. This convenience sample favors legible
single-line purchases. The private sidecar records four column boxes per
line. Replay the literal columns through the parser (O0) and independently
read the tight original crop (O5). The manual control ran on replay two.

- O0 matched 4/4 pairs. Full-page recognition matched 3/4.
- O5 read 4/4 amounts, matched 2/4 normalized literal rows and produced
  2/4 strict pairs. All four failed one-to-one column alignment for text
  and geometry swaps. Skip those swaps. No character or layout attribution
  for the remaining cases.
- No evidence here supports blanket line rereading. In P35-30 compare
  production and replay pixels first. Confirm failures on additional layouts,
  including split names and repeated prices, before selecting small-text
  regions. Keep unsupported cases unscored. No device or held-out claims.

## P35-30 · Resolution comparison

Use `scripts/evaluate-backup.py --resolution` with the simulator and local
archive. Optionally include the P35-29 `--verified-lines` file. This comparison
holds Vision settings and draft parsing fixed. Native uses the normal
preprocessor output or the original and its orientation. Replay renders
the P35-28 capped PNG. Neither route includes merchant retries or other
downstream recovery. Tile counts vary on identical replay pixels. Each
band extends 20% of its nominal height into each available neighbor.
Reproject observations to page coordinates and join at maximum common
clearance. Rotate run order per photo. Time OCR, stitching and draft parsing
only, excluding shared preparation and evaluation.

One iOS 27 simulator pass, 24 exposed photos, 0 failures, no holdout.
Exact item pairs consume each prediction once. Times in milliseconds.

| Input | Merchant | Date | Total correct / wrong / missing | Pairs checked + other | Predicted | Median / p95 |
|---|---:|---:|---:|---:|---:|---:|
| Native | 8 | 17 | 14 / 2 / 8 | 52 + 36 | 130 | 804 / 920 |
| PNG | 8 | 17 | 14 / 2 / 8 | 51 + 36 | 129 | 786 / 971 |
| Two | 13 | 20 | 13 / 2 / 9 | 49 + 36 | 135 | 1329 / 1479 |
| Four | 9 | 18 | 15 / 2 / 7 | 50 + 35 | 132 | 1982 / 2222 |

No photo hit the size cap. Native and PNG had identical ordered text on
22 photos and identical ordered boxes on 22. Native gained one pair and
lost none. Use native input for future comparisons. This does not establish
why the two paths differed. The combined simulator test process peaked at
1082 MiB RSS, including concurrent raster copies and test overhead. This is
neither per-route memory nor device usage.

Relative to PNG, two tiles gained 10 pairs and lost 12. Four gained 8
and lost 10. Both changed one total to a new incorrect value even though
aggregate wrong counts stayed flat. No excess repeated strict pair was
flagged. Within one box height of a seam, 60/146 and 114/289 baseline
observations lacked a nearby exact text match respectively. Segmentation
changes can also cause this, so these are not proven seam losses.
On the four manually aligned P35-29 references from one photo, native,
PNG, two and four matched 3, 3, 1 and 3 pairs. No net gain on those rows
justifies wider crop retries. Keep native whole-page reading. Defer adaptive
tiling until additional verified examples isolate small-text misses.

## P35-31a · Source observations

The native arm of `--resolution` builds a transient ReceiptSourceSnapshot
before parsing. It retains the unmodified reading pass and keys original
boxes by observation ID after reversing deskew and then photo adjustment.
Missing geometry stays absent. Only aggregate counts leave the test.
The native timing now includes this projection. Token ranges, row links
and candidate ownership remain pending.

## P35-31b · Token provenance

Each non-whitespace run retains its original substring and a stable identity
within the frozen pass (observation UUID and UTF-16 range). The untouched
source retains all separators. Repeated amounts stay distinct. Adjacent
Chinese characters and punctuation stay together. Geometry and confidence
remain at observation level. Only the aggregate token count is added to
the native resolution audit. Row grouping remains pending.

## P35-31c · Grouped rows

The native simulator probe links each grouped row to source token IDs in
parser order. UTF-16 ranges include the offset of the spaces inserted
between observations. Each source observation must occur exactly once,
including blank observations with no tokens. Missing geometry retains
the parser's input-order fallback. The audit adds only aggregate row
and linked token counts. Price assignment remains pending.

## P35-31d · Price candidates

Each amount accepted by the existing money parser retains its exact raw
substring, row range, enclosing token ID and observation-local UTF-16 range.
The native audit rejects duplicate source spans and reports aggregate counts.
Given proposals keyed by item anchor, the ownership helper returns only
one-to-one choices. Conflicts stay unresolved even if one claimant has
alternatives. The caller keeps the original proposals. Generating item
proposals and ranking candidate relationships remain for P35-32.

## P35-31 · Source replay

Run `scripts/evaluate-backup.py --source-replay --simulator <UDID> <archive>`.
The first simulator run captures one native Vision pass per eligible photo.
The second reloads the pass and transforms in a fresh test process, verifies
the original image digest and regroups without image decoding or OCR.
Both runs still need the archive for identity and scoring. Frozen data
and separate check files live only in private temporary staging, removed
on normal exit. A new invocation starts a new capture.

Each photo must reproduce its raw pass, projected boxes, ordered source
links, token ranges, price identities, parsed receipt, issues and draft
fields. Normalize generated line IDs by position and remap discount
references along with them. Compare the resulting fingerprint before
scoring. The shared projection extracts the existing inverse deskew
calculation without changing the production reading policy.

The fictional smoke and 24-photo iOS simulator runs passed, including
the source, frozen replay and preprocessor tests. All 24 photos matched
individually. All 1,460 observations had original boxes. All 3,402 tokens
linked across 872 rows. There were 315 price candidates and 24 rows with
multiple candidates. Both runs returned 130 items, 88/154 exact pairs,
14/24 correct totals, 2 wrong totals and 8 missing. The candidate ownership
guard is tested separately. P35-32 will generate and evaluate item proposals.

Median / p95 per photo was 967 / 1281 ms for capture and 117 / 192 ms for
replay. Timings include snapshot I/O, grouping and draft creation, excluding
archive reads, verification and scoring. Capture also includes preparation
and OCR. These are development measurements on exposed photos, with no
held-out or physical device claims.

## P35-32 · Purchase links

The parser rotates grouping coordinates only when vertical boxes, price
alignment and neighboring names agree. Original observations remain intact.
A barcode and price can share a separate row from the name when only one
direction fits the run. Printed quantity and rate lines require nearby
unclaimed sources, a separate amount column and a consistent extension.
Multibuy pricing supplies no inferred unit price. A signed numeric coupon
can reference the immediately preceding matching SKU in the same price
column, including repeated purchases.

Run `scripts/evaluate-backup.py --item-comparison` with the simulator and
local evaluation archive. Both parsers consume the same native Vision read
per photo. The first parser alternates by photo. Times cover image decoding,
preparation, OCR, grouping and draft creation, excluding archive I/O,
scoring, retries and UI. Parser times include grouping and draft creation.

| 24 exposed development photos | Legacy | Linked |
| --- | ---: | ---: |
| Exact normalized name and amount with currency | 88/154 | 102/154 |
| Checked / other pair hits | 52/96 + 36/58 | 61/96 + 41/58 |
| Predicted items | 130 | 159 |
| Pair precision / recall / F1 | 67.7% / 57.1% / 62.0% | 64.2% / 66.2% / 65.2% |
| Amount hits ignoring name | 108 | 135 |
| Quantity on matched pair | 3/37 | 10/37 |
| Unit / unit price on matched pair | 3/14 + 3/21 | 7/14 + 7/21 |
| Signed discounts / annotated ownership hits | 3/9 + 0/5 | 6/9 + 3/5 |
| Correct / wrong / missing totals | 14 / 2 / 8 | 17 / 2 / 5 |
| Median / p95 ms per photo | 946 / 1156 | 972 / 1153 |
| Parser median / p95 ms | 101 / 158 | 108 / 162 |

Six photos gained exact pairs. Fourteen additional reference items matched,
none were lost, and neither route reused a line source. Unmatched predictions
rose from 42 to 57. Exact scoring counts any transcription difference as
a miss. Equal name and amount duplicates are consumed in order, so individual
ownership can remain ambiguous. Quantity relation F1 rose from 14.3% to
38.5% (5 to 15 proposals). Four discounts have no ownership label, so scope
precision is unresolved. Manual review remains required. These simulator
measurements provide no held-out accuracy or device timing guarantee.

The paired run passed 99 tests with two skipped. A separate source replay
verified 24/24 first passes without repeating OCR.

## P35-33 · Settlement and tax evidence

The parser keeps tender, change and standalone transaction amounts separate
from sales. None can supply a missing total. Summary labels use nearby
columns in either tilt direction. Tax rows with a printed base and repeated
rate require agreement and an exact rounded extension. A tax summary cannot
be added again alongside its components. Arithmetic can raise a review flag
but cannot fill or replace an amount.

Run `scripts/evaluate-backup.py --fiscal-comparison` with the simulator
and local archive. Both routes use P35-32 purchase assembly, sharing one
native Vision pass per photo. The first parser alternates by photo. Timings
include decoding, preparation, OCR, grouping and draft creation. Archive I/O,
scoring, UI and optional retries are excluded.

| 24 exposed photos | P35-32 | P35-33 |
| --- | ---: | ---: |
| Correct / wrong / absent totals | 17 / 2 / 5 | 17 / 2 / 5 |
| Correct numeric totals ignoring currency | 17 | 17 |
| Matched subtotals / labelled | 13/21 | 17/21 |
| Matched taxes / labelled | 8/20 | 14/20 |
| Proposed subtotals / taxes | 13 / 8 | 17 / 14 |
| Explicit / suggested / unknown currencies | 5 / 0 / 19 | 5 / 6 / 13 |
| Correct item pairs / proposed items | 102 / 159 | 102 / 156 |
| Matched discounts | 6/9 | 6/9 |
| Median / p95 per photo, ms | 988 / 1173 | 990 / 1175 |
| Parser median / p95, ms | 107 / 164 | 108 / 167 |

All five explicit codes and six tax-based suggestions agreed with the
references. Suggestions are marked in editable drafts only. The remaining
13 have no resolved evidence, even where draft entry defaults to CAD.
The draft scores use the existing currency fallback. Taxes match by type
and exact money one-to-one. The 15th preliminary tax hit did not survive
the final stricter rules. No prior exact pair, subtotal or total was lost.

Seven card amounts, four change amounts and five generic transaction
amounts were identified. No independent tender labels exist in this archive.
Split payment, change and ambiguous amounts have synthetic tests only.
Two review flags occurred on receipts with correct totals. Neither wrong
total was flagged. These flags are unsuitable as an automatic error filter.

The simulator comparison had 109 passing tests, two skipped and zero
failures. This is a development regression set with no held-out or physical
device estimates.

A separate frozen-source replay verified all 24 first passes without OCR.

## P35-34 · Local candidate selection

The focused date and summary checks can preview OCR options on the
original. Preview highlights linked boxes without modifying the draft.
The user can copy a reading into the working copy and still cancel.
Payment and arithmetic checks link back to the printed rows. Monetary
choices require a clear printed amount and a two-decimal draft currency.

The simulator-only `--resolver-comparison` experiment uses one native Vision
read and one P35-33 draft per image. It considers missing merchants,
missing or order-sensitive dates, missing subtotals and missing or disputed
totals. Candidates come from header text, printed date interpretations
and labelled money with adjacent right-column evidence. Claimed line and
payment sources cannot supply an alternative amount. No item, tax or
currency predictions are generated by AFM.

The policies share the candidate list. A first-choice control selects the
first available ID. Core Advanced 3 receives bounded OCR excerpts and
returns only integer IDs. Zero declines, unsupported IDs are ignored, and
overlapping sources cannot populate two fields. An additional fill-only
policy filters the same answers to preserve existing values. References
are used only for scoring. Timing includes preparation, Vision and draft
creation, plus candidate construction and selection where applicable.
It excludes scoring, archive reads, UI, retries and manual correction.

| 24 exposed photos | P35-33 | First ID | AFM | AFM fill only |
| --- | ---: | ---: | ---: | ---: |
| Merchant | 9 | 11 | 10 | 10 |
| Missing merchant | 15 | 0 | 13 | 13 |
| Date | 17 | 15 | 15 | 17 |
| Total | 17 | 17 | 17 | 17 |
| Missing total | 5 | 4 | 5 | 5 |
| Subtotal (21 labelled) | 17 | 17 | 17 | 17 |
| Median ms | 963 | 965 | 1603 | 1603 |
| P95 ms | 1109 | 1113 | 1864 | 1864 |

The 19 calls took 671 ms median, including a 1376 ms first call.
Five photos needed no inference. Two invalid IDs were ignored. Of 15
missing merchants, only three had an exact candidate. AFM attempted two
and matched one. Six dates had alternatives and two correct dates were
lost when replacement was permitted. Only one total had a selectable
alternative and no subtotal did. No baseline date or amount miss was
recoverable by selecting from the supplied candidates. This limits the
conclusion to this candidate generator and dataset. Item pairs remained
102/154 in all arms. A separate first run reproduced the replacement
result with 1608 ms median versus 966 ms baseline.

Keep model selection out of the import path. Automatic first-ID selection
also introduced wrong values. Retain the manual source preview. The
simulator ran 54 tests with no failures. No held-out photos, physical
device timing or human correction-time measurements were used.
