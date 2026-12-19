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
