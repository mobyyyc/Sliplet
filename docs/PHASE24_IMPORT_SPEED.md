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

The two import sources meet at **Check photo**. Today, that screen leads to **Choose reading method**, where the local default still needs a second action and the AI card needs another action to proceed to privacy. That repetition can be removed across both sources. The native share extension already saves an image for later. Its confirmation and the later switch into Sliplet have a different purpose from choosing how to read the image.

The app also prepares images in multiple places. Camera capture prepares the confirmation thumbnail. The import view prepares its display image and cropped working image. Local recognition prepares its input, and optional cloud reading creates the flattened upload for explicit review. These are profiling candidates. UI automation alone cannot tell how much of the wait is image preparation, device recognition, or a live provider.

## P24-02 · Choose how to read from Check photo

Place explicit **Read on device** and, with a ready connection, **Read with AI** actions on the photo check. The local action starts offline reading. The AI action opens the existing privacy tools. The final image and per-upload approval remain required before the user sends it. Keep crop, rotation, retake and a clear route to AI connection settings.

Target one fewer tap on the ordinary offline path and two fewer taps on either connected AI path. Verify the disabled states while the photo is preparing, interrupted import recovery, manual entry after failure, and both presence and absence of an AI connection. Open imports saved at the old method step on a valid screen. Confirm that editing the image or changing the connection invalidates any prior upload approval as it does today.

## P24-03 · Profile the waits

Time the handoff or shutter to a usable photo preview, the read action to the review screen, and Finish to a usable saved receipt. Use repeat runs with the same fictional input and record local Vision, simulated AI latency and live provider latency separately when available. Instrument elapsed time and stage only. Select the largest reproducible, app-controlled wait for the next speed change.

## P24-04 · Verify the shorter workflow

Repeat both original journeys on the iPhone and with the native Photos share sheet. Cover an interrupted import, a queued share while locked, a duplicate photo, and the AI failure path. Compare tap counts and stage timings against P24-01. Verify that each save creates only one receipt and keeps its original attached.
