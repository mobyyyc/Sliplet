# Phase 43 · Everyday Refinement

Scope covers P43-01 through P43-09. All recordings, performance inputs and screenshots used fictional data. No device installation or account changes.

## Everyday flows

- **01** Archive, unarchive and Recently Deleted actions offer a contextual undo. The action checks the current feedback identity and record revision or trash token. A single destination assignment can open that wallet. Failed refreshes report committed changes accurately. The feedback clears on privacy cover and navigation. VoiceOver gets an announcement and manual dismissal.
- **02A** The first eligible populated wallet raises papers from the pocket with a 460 ms ease-out. Only the presentation offset changes. The pocket and controls stay fixed. Initial positioning precedes the rise. Empty, direct, covered and reduced-motion paths skip it. The workspace consumes the opportunity once. A recorded 13-paper relaunch shows the spread and settle.
- **02B and 03** Direct drag tracking stays independent of release. The remaining distance and velocity toward the destination determine a 120–340 ms monotone settle. A minimum initial slope avoids a second acceleration after holding. Retain the existing horizontal intent check, interruptible track, edge resistance and shared page indicator/feedback selection. Test cancellation, reversal in flight, fast releases, both edges, reduced motion, lock interruption, single-paper gestures and blocked regions under the pocket.
- **04 and 05** Large type separates amounts from wrapping text. Original navigation, corrections, draft cancellation and resumption retain their context. Next moves through compatible fields, with Done available on numeric keyboards. Reviewed wrapped names, attached discounts and source access.
- **06** A capture ID isolates each shutter request. Pausing invalidates stale callbacks, makes interrupted capture retryable and keeps a completed photo available. Covered interrupted imports, offline retry with renewed preview, manual entry after a failed read, and committed saves/deletes when refresh fails.
- **07** Each app language includes 1,128 strings and three privacy descriptions. English is the fallback. The three tables passed syntax and placeholder checks. All nonempty compiler-extracted app keys have translations. Settings and first launch were checked in both Chinese variants. Dynamically constructed messages and specialized workflows still need human linguistic review. User text and stored receipt values keep their original meaning.

## Motion evidence

Compared revision 1083d65 and this change on the same Simulator with the same test-only alternating favorite assignments. Both pages contained papers. The test cancels a 45 pt pull, then drags 155 pt each way with a 150 ms hold. Sampled video timestamps for changes exceeding 2/255 mean red-channel difference on a grid over the middle of the screen. Excluded pauses and the first delta after each hold.

| Segment | Prior | Revised | Revised repeat |
| --- | ---: | ---: | ---: |
| Forward drag, largest interval in ms | 23 | 23 | 35 |
| Reverse drag, largest interval in ms | 23 | 37 | 23 |
| Forward release, largest interval in ms | 47 | 20 | 18 |
| Reverse release, largest interval in ms | 40 | 30 | 42 |
| Visible release samples per direction | 13 | 16 | 16 |

The changed motion decelerated earlier, with more visible samples over the settle. Intervals varied across recordings. This sample cannot establish a consistent frame-rate improvement. Inspect 120 Hz pacing, early touch takeover, actual haptic timing and camera interruptions on hardware when authorized.

The repeated-return check selects exposed papers at three depths instead of tapping through the pocket. Vision sometimes split a synthetic heading at its separator. Screenshots confirmed the full name. The check now uses the unique visible demo number alongside the full accessibility name and checks for extra headings and saved counts. Five 13-paper round trips, three 30-paper round trips and a jump to the latest receipt passed, including return positions within two points.

## 08 · Library measurements

Reused the sorted search documents when constructing wallet order. Debug Simulator timings in milliseconds from ReceiptWalletLayoutTests.testSyntheticWalletScale and ReceiptWorkflowTests.testSyntheticLibraryReopenWithLazyOriginals.

| Records | Reopen to ready | Build in-memory wallet | Search | Purchase overview | Resident MiB |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 100 | 22 | 9 | <1 | 3 | 503 |
| 500 | 67 | 43 | 4 | 15 | 504 |
| 2,000 | 224 | 174 | 16 | 57 | 517 |
| 10,000 | 1,058 | 856 | 81 | 287 | 605 |

Reopen uses a fresh workspace and an encrypted synthetic store, excluding seeding and process startup. The separate in-memory test samples whole-process resident memory after each size. A thousand visibility queries per size selected at most seven papers. Originals remain unloaded on arrival and are released on return. Tiny test PNGs exercise lifetime only. Real photo memory, full cold-start latency and GPU costs require device measurements. No material speedup claim from these runs.

## 09 · Verification

Across targeted runs, 27 unit and 23 distinct UI checks passed. Tested light and dark appearances, small and larger screens, high contrast, maximum type, reduced motion, localization, sample save and wallet customization. The sample remains reachable by scrolling at maximum type on SE. The unsigned generic iOS Release build passed. No full-suite or physical-device sign-off.
