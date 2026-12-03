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

The iOS share extension accepts one receipt photo per share. Repeat **Share → Sliplet → Add for review** in Photos or Files to collect up to eight photos and 96 MiB total. Each photo receives confirmation after it is saved locally. If the inbox is full, review or discard a waiting photo in Sliplet before sharing another.

The unlocked Wallet offers **Review shared receipt** for a single waiting photo when there is no current import. With several waiting photos or an unfinished import, **To review** opens the list in arrival order with thumbnails and individual discard actions. **Continue import** gives priority to the unfinished photo. Once it is saved or discarded, another waiting photo can open in **Check photo** and use the existing reading options and AI upload confirmation.

Shared images use protected, backup-excluded storage and retain their original bytes. The app recognizes an image from the previous single-slot inbox. Each photo moves into the encrypted import checkpoint before its inbox copy is removed. Accepted IDs persist until their copies are removed so interrupted cleanup cannot offer a photo a second time.

The unsigned iOS Release build passed. Test execution and iPhone acceptance are deferred. The pending walkthrough covers three consecutive Photos shares, Files, a full inbox, restart, and an existing unfinished import. The storage regression cases are updated for competing submissions, legacy images, and interruption during handoff.

## P25-03 · Multiple photos in one share

Select up to eight photos in Photos, then use **Share → Sliplet → Add for review**. Sliplet confirms how many photos were added. They enter **To review** in the order supplied by the share sheet, subject to the existing eight-photo and 96 MiB inbox limits. Reading remains a separate choice for each photo. [Apple’s image-count key](https://developer.apple.com/documentation/bundleresources/information-property-list/nsextension/nsextensionattributes/nsextensionactivationrule/nsextensionactivationsupportsimagewithmaxcount)

The extension stages each photo with file protection and publishes the batch together. A photo that cannot be read or a selection that does not fit leaves the previously queued photos intact. Photos from an unsuccessful share are not queued. Previously queued single photos are still readable, and each photo in a batch can be removed individually.

The unsigned iOS Release build passed. Test execution and device acceptance are deferred. The pending walkthrough is to select three photos in one Photos share, confirm all three in Sliplet, and open each independently. Also try a selection larger than the remaining capacity.

## P25-04 · Easier queue review and resumable imports

When several photos wait, **Review next** opens the oldest one from Wallet and the waiting count opens the full inbox. **Continue import** takes precedence while an import is unfinished. Waiting photos can still be inspected with a zoomable preview. A confirmed discard is available from a row’s swipe action or menu.

**Keep for later** returns to Wallet after the current photo and progress are stored. The user can resume the import without saving it as a receipt. Thumbnail fades, the count transition, and queue movement follow Reduce Motion.

The iOS Release build passed. Simulator and iPhone acceptance are deferred. The pending walkthrough covers reviewing the next photo, previewing while another import is in progress, pausing and resuming, and discarding one waiting photo.

## P25-05 · Multiple photos from Sliplet’s photo picker

Use **Import → Photo library**, select photos, and confirm the selection in the system picker. A single selection opens **Check photo**. Multiple selections open **To review** once all selected photos have been stored. Sliplet uses the order in which the photos were selected, and limits the selection to the available inbox slots when the picker opens. One photo can still open directly when all inbox slots are occupied. [Apple’s ordered photo selection](https://developer.apple.com/documentation/photosui/phpickerconfiguration-swift.struct/selection-swift.enum/ordered)

When an import is unfinished, its options offer **Add photos to review** separately from **Choose another photo**. The add action queues the new photos without replacing the current import. Replacement still accepts one photo and asks for explicit confirmation. The picker and share sheet use the same protected batch storage. A selection can be canceled while Sliplet is preparing photos. Publication moves the batch together after staging is complete.

The unsigned iOS Release build passed. Simulator and iPhone acceptance are deferred. The pending walkthrough covers a single selection, an ordered three-photo selection, adding to the queue while an import is unfinished, and canceling while photos are preparing.

## P25-06 · Continue from a new save

After saving a new receipt or draft, the detail screen shows the waiting count and **Review next** when another photo is queued. The button opens the oldest waiting photo directly in **Check photo**. It is optional, so the user can keep reading the saved receipt, edit it, share it, or return to Wallet. Reopening a previously saved receipt through ordinary browsing does not show the shortcut. Checking the next photo still uses the existing reading choice and per-photo AI confirmation.

The unsigned iOS Release build passed. P25-09 verified this route from a newly saved draft in Simulator. The physical iPhone walkthrough is pending.

## P25-07 · Multiple images from Files

Use **Import → Files** to select receipt images. A single image opens **Check photo**. A multi-file selection opens **To review** after the batch is saved, in the order returned by the system picker. Files and Photos share the eight-photo and 96 MiB inbox limits. Existing supported image formats apply. If an import is unfinished, **Add files to review** queues more images and preserves the current checkpoint. **Choose another photo** still selects one replacement and asks for confirmation.

Sliplet opens each selected file with scoped access and coordinates reads for file providers. It releases access after the bounded read. The batch uses the same cancelable preparation and atomic local publication as Photos. If any selected file fails or the batch exceeds the remaining limits, the existing inbox and unfinished import are preserved. [Apple’s multiple-file importer](https://developer.apple.com/documentation/swiftui/view/fileimporter%28ispresented%3Aallowedcontenttypes%3Aallowsmultipleselection%3Aoncompletion%3A%29)

The unsigned iOS Release build passed. Simulator and iPhone acceptance are deferred. The pending walkthrough covers one file, a batch of local Files images, a file-provider image, and adding files while an import is paused.

## P25-08 · Skip exact duplicates at intake

The review inbox compares the bytes of incoming photos against each other and against photos already waiting. It keeps the first copy and reports how many were skipped. Sliplet’s own batch picker also checks originals already saved in the Wallet and the current unfinished import. The share extension can see only the shared review inbox. An exact saved-photo match from that entry point still uses the existing **Check photo** prompt after the Wallet is opened.

Matching uses the local SHA-256 digest of the original bytes. Different crops, photos, and encodings remain separate. The capacity limit and atomic publication apply to the new images that remain. The existing single-photo review flow still offers the choice to import another copy.

The unsigned iOS Release build passed. Simulator and iPhone acceptance are deferred. The pending walkthrough covers a repeated share, a mixed selection with a saved and an unfinished photo, and distinct photos of the same receipt.

## P25-09 · Mixed-batch Photos acceptance

On an isolated iPhone 15 Pro Simulator running iOS 27.0, the native Photos picker queued two fictional receipt photos. A second selection reused one of the waiting photos and included a new one. The inbox reported **1 added for review**, **1 duplicate skipped** and **3 waiting**. The photos opened in their original queue order. Each was read on device and saved as a draft. **Review next** opened the next photo directly from each of the first two saved drafts. After the last save and an app relaunch, Wallet showed three saved receipts and the import queue was empty.

Eleven focused unit tests also passed, covering inbox limits and recovery, Files queueing, and resuming after a save. The native walkthrough exercised the in-app Photos picker and draft saves. Native Files, the system share sheet, Gemini, finalizing a receipt, and the physical iPhone were outside this run.

Phase 24's physical capture and Photos-share acceptance stays tracked in its original record.
