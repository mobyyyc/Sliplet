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

Time the handoff or shutter to a usable photo preview, the read action to the review screen, and Finish to a usable saved receipt. Use repeat runs with the same fictional input and record local Vision, simulated AI latency and live provider latency separately when available. Instrument elapsed time and stage only. Select the largest reproducible, app-controlled wait for the next speed change.

## P24-04 · Verify the shorter workflow

Repeat both original journeys on the iPhone and with the native Photos share sheet. Cover an interrupted import, a queued share while locked, a duplicate photo, and the AI failure path. Compare tap counts and stage timings against P24-01. Verify that each save creates only one receipt and keeps its original attached.
