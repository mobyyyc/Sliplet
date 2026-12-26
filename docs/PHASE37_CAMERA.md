# Phase 37 · Camera-first receipt capture

Implemented and verified in Simulator. Physical acceptance deferred by request. One tap takes you from Wallet to the viewfinder, with the shutter ready once permission and hardware allow it. Opening the viewfinder never captures an image, starts recognition or authorizes an upload.

## P37-01 · Open the camera directly

Keep the wallet switcher, pocket, scroll anchor and existing plus position. In an unlocked, ready wallet, tapping + opens ReceiptCameraView directly. Keep the existing import identifier and give the button a descriptive VoiceOver label and hint covering camera, Photos and Files. Guard repeated taps. Keep Review, Resume draft and To review separate, including access to any displaced queue or discard actions. Audit the single waiting image and paused import branches in ReceiptHome.walletImportActions. Never replace work silently.

## P37-02 · Viewfinder and controls

Use the existing live rear preview, edge guides and shutter. Put Close at top left and keep the center clear. Place Photos (photo.on.rectangle), a 72 pt shutter and Files (folder) on one bottom row above the safe area. Center the shutter independently of side labels. Use restrained translucent controls with at least 44 pt side targets. Use an icon to avoid requesting library access for a thumbnail. Adapt to landscape with a side rail, larger text, higher contrast and Reduce Motion. Keep guidance short and outside the guide. Keep the two import options reachable during startup and after denial, restriction or failure. Disable competing actions during capture.

## P37-03 · Photos and Files inside capture

Present the chosen system picker over the capture surface. Pause live capture behind it. Cancelling returns to the same camera state without a wallet flash, another menu or a permission loop. Closing the camera returns to the original wallet and position. A valid single selection or shutter capture leads once to Check photo. Retake returns to capture. Keep the current per-image reader choice and explicit upload consent. Reuse ReceiptPhotoPicker and file import handlers for supported images and single-page PDFs. Multi-selection keeps the existing queue limits and To review destination. Keep errors recoverable in context.

## P37-04 · Interrupted work and quick capture

Keep Quick capture as an optional labeled camera control above the shutter row. Default to normal capture on each entry. When enabled, show that it applies only to the shutter and reads locally. Preserve encrypted queuing and review. For an unfinished import, route new inputs to the waiting queue if supported. Explain this before capture and show remaining capacity. If full, keep the existing work intact and offer To review. Explicit replacement stays a separate single-selection flow with confirmation. Check session identity on every callback, stop capture on dismissal or backgrounding, and ignore stale results after lock. Do not change storage formats or recognition engines.

## P37-05 · Acceptance

Land the routing and control changes together before shipping. Update existing menu-dependent tests and camera instructions. Use fictional simulator fixtures for direct entry, double taps, all three sources, both picker cancellations, retake, failure recovery, denied access, pending work, full queue, lock interruption, multiple selection and returning to the same wallet. Confirm zero source dialogs on the normal path and no duplicate imports. On a physical phone compare tap-to-first-live-frame and tap-to-shutter-ready cold and warm, inspect transitions and verify focus, rotation and permission behavior. Record physical results separately.

For the system photo picker tests, seed an isolated English-language simulator with three fictional receipt JPEGs dated January 1–3, 2036. The tests locate those fixtures by year. Use the T05Workflow scheme. See [camera instructions](CAMERA.md) for the deferred device checks.

## Next

Phase 38 is reserved for Smart Shopping, including product history, confirmed item matching and shopping-list improvements. Insights remains in the backlog.
