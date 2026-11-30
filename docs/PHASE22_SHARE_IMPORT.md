# Phase 22 · Import from the iOS share sheet

## P22-01 · Existing flow and recommendation

The share sheet is a candidate for capturing a receipt already open in Photos or Files so it can be read later. Keep the Wallet's import button as the direct route when the user is ready to read a receipt now.

On November 29, 2026, the iPhone 15 Pro Simulator on iOS 27.0 exercised the unchanged app at `3108a45`, using the same fictional PNG in the system photo library and in a local Files folder. The endpoint was **Choose how to read**, after **Check photo**. Recognition, saving a finished receipt and opening Sliplet from another app are outside the counts.

| Start in Wallet | Taps to the reading choice | Observed route |
| --- | ---: | --- |
| Photo library | 4 | Import → Photo library → select image → Continue. First-use system information, if shown, is separate. |
| Files | 7 from the tested location | Import → Files → Browse → On My iPhone → folder → select image → Continue. The last location and recents can change the number of navigation taps. |

When a receipt is already on screen in Photos or Files, the current route also requires switching to Sliplet and selecting the image again. The proposed route starts with **Share → Sliplet → Add for review**. It acknowledges the capture and returns to the source. The user later opens Sliplet, taps **Review shared receipt**, and continues through **Check photo**. This removes reselecting the image from the capture moment. It does not establish that the entire recognize-now journey is faster. A share extension has its own lifecycle, and the iOS Share extension point does not support the documented `NSExtensionContext.open` route. [Apple extension lifecycle](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/ExtensionOverview.html) · [Supported URL-opening extension points](https://developer.apple.com/documentation/foundation/nsextensioncontext/open%28_%3Acompletionhandler%3A%29)

## First-version design

- Accept one receipt image from Photos or Files. Match the app's JPEG, PNG and HEIF/HEIC scope. Check the actual representation and apply the existing byte and image limits. PDFs and multi-select are separate product decisions.
- Confirm **Add for review** in the share sheet. Show success only after a durable local handoff. Provide a retryable error if the file is unavailable, unsupported, too large or the slot is occupied. No automatic recognition or upload.
- Give the extension and app access to one protected handoff through an App Group. Store the image with iOS Complete Protection and exclude the handoff from backups. The existing wallet, credentials and private encryption key stay in the app's private storage. Stage and publish atomically, coordinate concurrent access, and copy a temporary provider URL before its callback returns. Apple's capability table lists App Groups for Apple Developer accounts, including the no-cost category. Provisioning and access for Sliplet's actual app and extension still need a device check. [Apple App Group guidance](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/ExtensionScenarios.html) · [Supported iOS capabilities](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) · [Provider file lifetime](https://developer.apple.com/documentation/foundation/nsitemprovider/loadfilerepresentation%28fortypeidentifier%3Acompletionhandler%3A%29)
- Surface **Review shared receipt** only once Sliplet is unlocked and ready. If an unfinished import already exists, keep **Continue import** available and display the shared image as a separate action. Use the existing explicit replacement confirmation if the user chooses to switch. Declining replacement leaves the shared image available. A second share while the slot is occupied leaves the first intact and asks the user to review or discard it in Sliplet.
- Reuse **Check photo**, reading-method choice, duplicate handling and the existing AI upload consent. Remove the handoff only after a durable encrypted import checkpoint or after an explicit discard or decision to use an existing duplicate. Use a stable handoff ID to recover across interruption between saving the checkpoint and deleting the shared copy. Keep filenames and receipt contents out of diagnostics. [Import entry points](../Sliplet/UI/ReceiptHome.swift) · [Import workflow](../Sliplet/UI/ReceiptWorkspace.swift)

## P22-02 · One-image prototype

Choose **Share → Sliplet → Add for review** in Photos or Files. After Sliplet confirms the local save, **Done** returns the user to the source. In the unlocked Wallet, **Review shared receipt** opens the photo check and reading-method choice. The shared receipt has its own discard action. When an unfinished import exists, both actions remain available. Selecting the shared receipt offers **Keep current import** and **Replace import**.

From an open photo, the tested deferred route takes four taps to queue the image. A later app switch and two taps reach the reading-method choice. The Files test starts from a visible file and uses a long press to open its share action. From Wallet, the existing route takes four taps for Photos and seven for the Files folder used in P22-01. The native extension saves reselecting an already-open image. These counts do not measure human completion time or show the immediate Photos route getting faster.

The app signs the share extension under the same team and retains its existing bundle identifier. Both embedded provisioning profiles include the same App Group. Apple requires iOS App Groups to be registered and associated with each target. [Configuring App Groups](https://developer.apple.com/documentation/xcode/configuring-app-groups)

### Verification

- iPhone 15 Pro Simulator, iOS 27.0. A fictional photo sent from the native Photos share sheet waited while the app was locked, appeared after unlock, and resumed after relaunch at the selected reading step. A second share while the slot was full left the first intact.
- A fictional PNG sent from the native Files context menu left the unfinished import available after **Keep current import**. **Replace import** then adopted the shared image and reached the reading-method choice.
- Sixteen unit and storage cases passed, including HEIC, competing submissions, invalid images, interrupted staging, stale removal, acceptance after restart, the existing exact-photo duplicate route, and encrypted persistence.
- The existing fictional AI upload UI test passed, including renewed consent after editing the hidden areas. The encrypted acceptance record prevents an accepted image from reappearing if the app stops before deleting the shared copy.
- The signed iPhone Release build passed. Code signatures and the App Group were verified for both targets. Physical behavior and the owner's everyday usage are pending. The prototype was not installed on the owner's phone.

## P22-03 · Personal-use check

When the owner requests a device update, try one ordinary receipt photo and one Files image. Check whether deferred capture saves a repeat visit to the image picker. Include the locked-wallet and existing-import cases. Keep the prototype if this is a recurring workflow. Human timing and live usage should be recorded separately from Simulator automation.
