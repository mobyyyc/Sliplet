# Phase 25 · Collect receipts now, read them later

## P25-01 · Consecutive-share baseline

**Question.** Can someone collect several receipt photos from the iOS share sheet, stay in Photos, and review the receipts later in Sliplet?

**Method.** Run the unchanged app at `9a8a80f` on an isolated iPhone 15 Pro Simulator running iOS 27.0. Open three distinct fictional receipt PNGs in Photos and share each separately. Start with an empty share inbox. Count taps from an already open photo after the Sliplet share action is visible. Exclude navigating between photos, setup, and switching apps. Stop at Check photo. The test sends nothing to recognition services.

| Share from Photos | Result | Taps |
| --- | --- | ---: |
| First photo | **Added for review**. Tap **Done** to return to Photos. | 4 |
| Second photo | **Add for review** reports that a receipt is already waiting. | 3 to the message |
| Third photo | The same message appears. | 3 to the message |

The Wallet's **Review shared receipt** action still opens the first photo. With an unrelated unfinished import in the test wallet, **Continue import** remains available and the shared photo can only take over after explicit confirmation. Four existing storage tests also passed, covering competing submissions, invalid and interrupted writes, HEIC, and checkpoint recovery. The concurrency test verifies that a rejected share leaves the first image intact. These checks establish the interruption in Simulator. They do not measure how often it happens or how long it takes in everyday use.

There are two independent one-image limits. iOS receives a maximum of one image in the extension declaration, and the shared inbox rejects another submission while an image is waiting. Inside Sliplet, accepting a shared photo moves it into the existing single active import checkpoint. Repeated collection therefore forces a trip back to Sliplet after the first photo, and can present a replacement decision if an import is already in progress. [Share activation](../Configuration/ShareExtension-Info.plist) · [Inbox storage](../Sliplet/Persistence/SharedReceiptInbox.swift) · [Import handoff](../Sliplet/UI/ReceiptWorkspace.swift)

## P25-02 · Bounded inbox for individual shares

- Let the user repeat **Share → Sliplet → Add for review** from Photos or Files without visiting the Wallet between photos. Confirm each photo only after it is stored. Start with a small inbox that can hold at least the three baseline photos, with explicit count and storage limits. When full, show how to free space and preserve every waiting photo.
- When one photo waits and there is no unfinished import, keep the one-tap **Review shared receipt** shortcut. When several photos wait, show one **To review** entry with its count in the unlocked Wallet. List waiting photos in arrival order with an individual discard action. Keep the direct camera, Photos, and Files import paths.
- Keep one active import. If there is an unfinished import, offer **Continue import** first and let the remaining photos wait. When the user finishes or discards the current import, allow them to choose another. Open each photo in the existing **Check photo** flow. AI sends still require the existing per-photo confirmation.
- Preserve existing waiting images, protected storage, backup exclusion, and stable handoff IDs. Remove only the accepted image after the encrypted checkpoint commits or when the user explicitly discards it. Test concurrent shares, a full inbox, app interruption, a legacy waiting image, and an existing unfinished import.
- Re-run the three-photo scenario through Photos. All three should wait locally, and each should open independently. Verify Files as well. Confirm the workflow on iPhone before judging real usage.

After that, use the same three-photo scenario to decide whether selecting multiple images in a single Photos share is worth its own change. Phase 24's physical capture and Photos-share acceptance stays tracked in its original record.
