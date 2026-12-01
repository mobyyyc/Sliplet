# Phase 24 · Faster receipt import

The goal is to reduce the time and interaction needed to save an ordinary receipt from the camera or an image already open in Photos. Keep the photo tools, explicit upload consent and visible correction path available during the shorter flow.

## P24-01 · Measure the current journey

Baseline source: `596791f`. The starting points are the unlocked Wallet for camera capture and an already-open image in Photos for sharing. Count deliberate taps until the saved receipt opens and confirm it appears in Wallet. Record the app switch and share-sheet discovery separately. A first-use permission, retake, crop, cover, correction, or duplicate decision is a separate scenario.

Three UI runs passed on the iPhone 15 Pro Simulator with iOS 27.0. The camera fixture supplied an existing fictional image. The Photos route used the system share sheet and the actual Sliplet extension, with the repository's synthetic receipt photo. Vision ran locally for the offline route. The connected AI routes used a local response fixture and a fictional credential.

| Start and reading method | Taps to save | Result |
| --- | ---: | --- |
| Wallet, camera, on-device | 6 | Saved draft. The fixture had unresolved fields at review. |
| Wallet, camera, connected AI | 10 | Finished receipt with the complete test response. |
| Open photo, native Photos share, connected AI | 12 plus one app switch | Four taps to queue and dismiss the share confirmation, then eight from Wallet through Finish. No extra share-sheet discovery was needed in this run. |

On the observed runs, the camera shutter to actionable photo check took about 1.9 s, accepting the queued image to actionable photo check took 1.4 s, and photo check to reading-method choice took about 2.2 s. The on-device read action reached review in 1.4 s with the camera fixture. Opening the share extension took about 3.5 s in its single run. These are tap-to-control observations from XCTest, which include automation overhead. The camera hardware and live provider times have not been measured. The AI fixtures verify the sequence and do not supply provider timing. Physical iPhone observations are pending.

The two import sources meet at **Check photo**. In the baseline, that screen led to **Choose reading method**. The local default needed a second action, and the AI card needed another action to proceed to privacy. The native share extension saves an image for later. Its confirmation and the later switch into Sliplet serve that handoff.

The app also prepares images in multiple places. Camera capture prepares the confirmation thumbnail. The import view prepares its display image and cropped working image. Local recognition prepares its input, and optional cloud reading creates the flattened upload for explicit review. These are profiling candidates. UI automation alone cannot tell how much of the wait is image preparation, device recognition, or a live provider.

## P24-02 · Choose how to read from Check photo

**Check photo** offers **Read on device** and, with a ready connection, **Read with AI**. The local action starts offline reading. The AI action opens the privacy tools. The final flattened image and fresh per-upload approval are required to send it. Editing the image or covers, changing the connection, and leaving confirmation invalidate the prepared upload and its approval. Crop, rotation, retake, and AI settings are accessible from Check photo. Imports saved at the former reading-method step resume on Check photo with edits and covers intact.

The same three journeys were repeated in Simulator with fictional input and a local AI response fixture.

| Start and reading method | Baseline taps | New taps |
| --- | ---: | ---: |
| Wallet, camera, on-device, save draft | 6 | 5 |
| Wallet, camera, connected AI, finish | 10 | 8 |
| Open photo, native Photos share, connected AI, finish | 12 plus one app switch | 10 plus one app switch |

55 unit tests and 13 Simulator UI tests passed. Coverage includes legacy checkpoint restore, interruption and relaunch, AI setup and cover retention, upload consent, photo replacement and discard, manual entry after a failed read, landscape, and large text. The unsigned iPhone Release build passed. These runs verify interaction counts. Physical iPhone and live provider timings are pending.

## P24-03 · Profile the waits

The profiling run uses the P24-02 routes on the iPhone 15 Pro Simulator (iOS 27.0). Each route has three successful samples with the same fictional input per route. One Photos attempt stopped before sharing when the test opened an already selected photo and hid its toolbar. The replacement run checks whether the toolbar is already visible. The native Photos share uses the real extension. Apple Vision runs locally. The AI transport uses an in-process mock with an added 800 ms response wait. No cloud request was made.

The opt-in Debug launch argument `--measure-receipt-import` emits fixed stage names and elapsed milliseconds under the local `ReceiptImportTiming` log category. The app records no image, receipt text, receipt identifier, credential, or network data. UI measurements run from a tap to an enabled control and include XCTest overhead. The app's stage measurements use a monotonic clock and end when the workflow state is ready, so they have a different boundary from the UI observations.

| Median per route | Camera · on device | Camera · AI | Photos share · AI |
| --- | ---: | ---: | ---: |
| Recorded app stages through photo preparation | 626 ms | 626 ms | 110 ms |
| Read to review state | 535 ms | 886 ms | 859 ms |
| Save to detail state | 27 ms | 26 ms | 48 ms |
| Save through wallet refresh, when detail actions are enabled | 160 ms | 153 ms | 166 ms |
| XCTest tap to enabled photo controls | 1.87 s | 1.86 s | 1.46 s |
| XCTest read to enabled review controls | 1.46 s | 1.45 s | 1.45 s |
| XCTest save to enabled detail controls | 1.48 s | 1.48 s | 1.45 s |

The Photos interval starts when the user opens the queued image in Sliplet. Opening the share extension itself had a separate XCTest median of 2.77 s, including system presentation and automation. The app-stage row sums the recorded stages for each run and leaves out the gaps between those stages.

Across six camera runs, the dismissal before Sliplet starts the import took 541–544 ms. The camera-side image decode took 6–10 ms, import validation took 38–81 ms, and preparation for Check photo took 26–66 ms. The camera model decodes a thumbnail before dismissing, but the screen only shows “Opening photo.” Check photo then creates a second thumbnail. The camera fixture does not exercise real shutter hardware or a full-resolution photo.

The on-device Vision job itself had a 515 ms median. The six simulated AI response stages took 813–880 ms, including the injected wait and URLSession overhead. The remaining time from Send to review after subtracting the response stage was 10–23 ms. Upload preview preparation was measured before Send, with medians of 11 ms for the camera fixture and 62 ms for the Photos fixture. Live Gemini latency and physical iPhone timings remain unmeasured. The unsigned iPhone Release build passed, and the profiling launch argument is absent from the Release binary.

Prioritize the camera-to-Check-photo transition, which contributes roughly 0.54 s on both camera routes. Start preparation during the existing camera dismissal and reuse a single correctly oriented preview where possible. Preserve the original bytes and their validation, retain the native transition, and leave the recognition model and upload consent rules intact. Measure the same handoff again before deciding how much time the change saves.

## P24-04 · Prepare the photo during the native camera transition

When capture delivers encoded bytes, Sliplet begins validating the original and preparing its oriented preview as the full-screen camera closes. Check photo uses that preview for its initial image. Rotating, cropping, local recognition, and an explicitly confirmed AI upload continue to use the appropriate original or adjusted image bytes. An unfinished import replacement still requires confirmation before the new photo is saved.

The timing comparison uses six camera runs at each revision on the iPhone 15 Pro Simulator, three with on-device reading and three with mock AI. Elapsed app time runs from the shutter through both camera dismissal and photo readiness, using the timestamps of those events.

| Camera milestone | P24-03 | P24-04 |
| --- | ---: | ---: |
| Median elapsed app time from shutter through both milestones | 669 ms | 613 ms |
| Median photo readiness relative to camera dismissal | 116 ms after | 547 ms before |
| Median XCTest tap to enabled photo controls, on-device route | 1.87 s | 1.85 s |
| Median XCTest tap to enabled photo controls, AI route | 1.86 s | 1.89 s |

The photo was prepared before the cover closed in every new sample. The median combined app interval dropped by 56 ms. The native camera dismissal varied more in this run, and the automation-level tap timings showed mixed changes.

All nine timing runs completed. The camera routes took five taps to save an on-device draft and eight to finish with mock AI. The native Photos share took ten taps and one app switch to finish with mock AI. Each tap count held across all three runs of its route.

56 unit tests and seven additional Simulator UI checks passed, along with the unsigned iPhone Release build. Coverage includes an EXIF-rotated JPEG, byte-for-byte original retention after relaunch, repeated Save taps, photo replacement, a saved duplicate, retake, landscape, a Photos share queued while locked, AI timeout recovery, and upload consent after interruption. The old camera test expected the app to discard a captured photo on backgrounding. It failed the same way on P24-03. The revised test verifies explicit discard and confirms that the unfinished photo resumes after a background interruption.

### iPhone verification

Confirm the first photo and a retake are upright on a physical iPhone, then save and reopen one receipt to check that its original is present. Repeat using an image shared from Photos while Sliplet is locked. Record physical shutter-to-photo and live Gemini timings separately from Simulator results.
