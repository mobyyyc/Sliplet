# P38-11 · Acceptance and repeat use

## Simulator results

Compared with [the first-use baseline](P38_01_BASELINE.md) using fictional purchases and simulated capture. No real camera, personal records, live sync, cloud requests or analytics SDK.

| Task | P38-01 | P38-11 |
| --- | --- | --- |
| Capture and save draft | 4 taps | 4 taps (+, shutter, Read on device, Save draft). Back adds one. |
| Quick capture | 3 taps to pending | 3 taps to pending, fourth opens review. Saving remains separate. |
| Capture with unfinished import | 2 taps | 2 taps to queue. Existing work survives. |
| Show original from matching result | 2 taps | 1 tap. Closing restores query, filter and result position within 4 pt. |
| Capture button after save | 85 pt shift, 64 to 48 pt | 0 pt shift, 64 pt throughout |

No false saved confirmation observed in the exercised paths. The mixed inbox test distinguishes pending import, waiting photo and saved draft. Automated first-draft waits to the next control were 2.37, 1.93, 5.44 and 1.70 seconds respectively. Local reading deserves an isolated retest. These waits include test automation and concurrent simulators and cannot establish device latency.

T05Workflow covered capture interruption and backgrounding, the mixed queue, 500-record search, direct original return and History group review. The SE (3rd generation) simulator covered largest-text undated navigation, dark search with reduced motion and structural accessibility checks, grouping and stopping a long read. The first large-text run placed the status bottom about 30 pt into the Stop region. Short layouts now omit the decorative printer at accessibility sizes. Workflow and overview tests also exercise reversal, cancelled gestures, restoration and late original loads after returning. Automated element, description and hit-region checks leave spoken VoiceOver navigation unverified.

## Local suggestions

Run PurchaseLinkTests/testLocalOrganizationAcceptanceAcrossRanges. Each window repeats the same 12 positive and five negative development pairs on its inclusive boundaries. No held-out examples. The earlier P38-05 comparison found 4 true suggestions and one false suggestion. The current translation pair remains missed. No choices are preselected.

| Window | Precision | Misses | False suggestions / unintended merges | Rows | Median ms | Max sampled process KiB | Max sampled increase KiB | Cancel and retry |
| --- | --- | --- | --- | ---: | ---: | ---: | ---: | --- |
| Week | 11/11 | 1/12 | 0 / 0 | 21 | 2 | 420752 | 0 | Pass |
| Month | 11/11 | 1/12 | 0 / 0 | 90 | 7 | 420784 | 16 | Pass |
| Six months | 11/11 | 1/12 | 0 / 0 | 549 | 42 | 422064 | 688 | Pass |

Timing uses a separate library of 190 daily receipts across three stores, three repeated products per day, ending October 10, 2026 UTC. Windows include 7, 30 and 183 days on that date. Three warm simulator runs include preview, local matching, scheduling and proposal construction. Excludes fixture creation, rendering, image I/O and model inference. RSS samples cover the entire test process during polling and at completion. Brief peaks may be missed and zero growth can reflect reuse. Immediate cancellation published no candidates, a cancelled worker threw and retries returned three distinct groups with unique rows. No overwritten originals, unintended merges, duplicates or lost exclusions observed across the matching and persistence checks. Large archive and library stress, private fixtures and the model probe were excluded.

## Pending opt-in checks

Recruit five first-time volunteers when available. With fictional receipts, ask each to save a purchase, explain what is saved versus waiting, then retrieve its original by item. Give no hints before recording success. Tally unaided saves and retrievals separately (target ≥4/5 each), taps, help and any false saved confirmation (target zero). On device, check VoiceOver order, state announcements, Stop and focus return with large text and reduced motion.

For consenting participants only, collect anonymous yes/no feedback on day 2 and day 14. Count day-2 savers among respondents who had a receipt to save that day. Count successful later retrievals among respondents who needed an original during days 2–14. Report no opportunity, declined and missing separately. Collect no receipt contents or identifiers. No volunteer or retention results yet.
