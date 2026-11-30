# Phase 22 · Import from the iOS share sheet

## P22-01 · Existing flow and recommendation

The share sheet is a candidate for capturing a receipt already open in Photos or Files so it can be read later. Keep the Wallet's import button as the direct route when the user is ready to read a receipt now.

On November 29, 2026, the iPhone 15 Pro Simulator on iOS 27.0 exercised the unchanged app at `3108a45`, using the same fictional PNG in the system photo library and in a local Files folder. The endpoint was **Choose how to read**, after **Check photo**. Recognition, saving a finished receipt and opening Sliplet from another app are outside the counts.

| Start in Wallet | Taps to the reading choice | Observed route |
| --- | ---: | --- |
| Photo library | 4 | Import → Photo library → select image → Continue. First-use system information, if shown, is separate. |
| Files | 7 from the tested location | Import → Files → Browse → On My iPhone → folder → select image → Continue. The last location and recents can change the number of navigation taps. |

When a receipt is already on screen in Photos or Files, the current route also requires switching to Sliplet and selecting the image again. The proposed route starts with **Share → Sliplet → Add for review**. It acknowledges the capture and returns to the source. The user later opens Sliplet, taps **Review shared receipt**, and continues through **Check photo**. This removes reselecting the image from the capture moment. It does not establish that the entire recognize-now journey is faster. A share extension has its own lifecycle, and the iOS Share extension point does not support the documented `NSExtensionContext.open` route. [Apple extension lifecycle](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/ExtensionOverview.html) · [Supported URL-opening extension points](https://developer.apple.com/documentation/foundation/nsextensioncontext/open%28_%3Acompletionhandler%3A%29)

## Proposed first version

- Accept one receipt image from Photos or Files. Match the app's JPEG, PNG and HEIF/HEIC scope. Check the actual representation and apply the existing byte and image limits. PDFs and multi-select are separate product decisions.
- Confirm **Add for review** in the share sheet. Show success only after a durable local handoff. Provide a retryable error if the file is unavailable, unsupported, too large or the slot is occupied. No automatic recognition or upload.
- Give the extension and app access to one protected handoff through an App Group. Store the image with iOS Complete Protection and exclude the handoff from backups. The existing wallet, credentials and private encryption key stay in the app's private storage. Stage and publish atomically, coordinate concurrent access, and copy a temporary provider URL before its callback returns. Apple's capability table lists App Groups for Apple Developer accounts, including the no-cost category. Provisioning and access for Sliplet's actual app and extension still need a device check. [Apple App Group guidance](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/ExtensionScenarios.html) · [Supported iOS capabilities](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) · [Provider file lifetime](https://developer.apple.com/documentation/foundation/nsitemprovider/loadfilerepresentation%28fortypeidentifier%3Acompletionhandler%3A%29)
- Surface **Review shared receipt** only once Sliplet is unlocked and ready. If an unfinished import already exists, keep **Continue import** available and display the shared image as a separate action. Use the existing explicit replacement confirmation if the user chooses to switch. Declining replacement leaves the shared image available. A second share while the slot is occupied leaves the first intact and asks the user to review or discard it in Sliplet.
- Reuse **Check photo**, reading-method choice, duplicate handling and the existing AI upload consent. Remove the handoff only after a durable encrypted import checkpoint or after an explicit discard or decision to use an existing duplicate. Use a stable handoff ID to recover across interruption between saving the checkpoint and deleting the shared copy. Keep filenames and receipt contents out of diagnostics. [Import entry points](../Sliplet/UI/ReceiptHome.swift) · [Import workflow](../Sliplet/UI/ReceiptWorkspace.swift)

## P22-02 · Next decision

Compare two everyday situations: saving an already-open image for later and reading it immediately. Advance to a one-image prototype if the first occurs often enough to justify the entry. Time the two routes to the same endpoints, including later review, and confirm the group entitlement on both signed targets. Verify Photos and Files, app lock, interrupted transfers, a pending import, duplicates, and a full slot. Share-sheet behavior, provisioning with Sliplet's signing team, and personal usage were not tested in P22-01.
