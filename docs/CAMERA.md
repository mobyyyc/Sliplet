# Guided receipt camera

> Historical evaluation tools, phase reports, and screenshots are available in Git at revision `e3c90e1`.

Tap **+** in Wallet to open the rear camera. Opening the camera does not take a photo or start a read. In portrait, Photos sits to the left of the shutter and Files to the right. In landscape the controls move to a side rail. Tap the top-left close control to return to the same wallet.

- **Shutter** opens Check photo. Retake goes back to capture. Check the edges, crop or rotate if needed, then choose a reader. An image upload still needs explicit approval. Capture preserves the original image and orientation, does not save a copy to Photos and does not use the microphone.
- **Quick capture** is off each time the camera opens. Enabling it changes only the shutter. The photo is encrypted for on-device reading and the wallet reopens. Review it before saving. Selecting an existing photo still offers the reader choice.
- **Photos and Files** use the system pickers. Cancel returns to capture and keeps the selected mode. Single photos open Check photo. Single-page PDF receipts use the PDF review path. Multiple selections go to To review, subject to the existing inbox limits.
- **Unfinished import** keeps its own resume and options controls. When an import is paused, new captures and selections from + go to the queue. A full queue offers To review. Replacing the existing import is a separate explicit action with a confirmation.
- **Access and interruption**. Camera permission is requested on camera entry. Denied access offers Settings. Restricted access and missing cameras still allow Photos and Files. Capture failures offer retry. The camera pauses behind pickers and during inactivity. Backgrounding ends the capture session and drops unaccepted selections.

Rotation follows Apple's [camera rotation coordinator](https://developer.apple.com/documentation/avfoundation/avcapturedevice/rotationcoordinator), for both the live preview and encoded capture orientation. Session startup follows the [AVCaptureSession API](https://developer.apple.com/documentation/avfoundation/avcapturesession/startrunning()).

## Try it on your iPhone

1. Open `Sliplet.xcodeproj`, keep your Personal Team selected, choose your connected iPhone as the run destination, and press **Command-R**.
2. Tap **+** in Wallet and allow Camera access.
3. Put the receipt on a plain surface in even light. Include its top and bottom inside the guide; move farther away for long receipts. Tap the shutter.
4. Check sharpness and edges. Try **Retake**, photograph the receipt again, then choose **Read on device**. In review, open **Original** and check items, date and printed totals. Save a draft if anything still needs correction.
5. Try portrait and landscape, a short and a long receipt, and cancellation. Lock/background the app with an unaccepted photo, then return; capture should be gone. Check both home/detail paper motion on the physical device too.

If you denied Camera, use **Open Settings**, enable Camera for Sliplet, and tap **+** again after returning to the app. Apple Intelligence is not used by this workflow.

## Verification scope

Simulator has no physical camera. Debug tests inject clearly fictional image bytes and camera states only when the isolated synthetic store is explicitly selected. They test the Check photo, Vision, review and storage path, cancellation, background clearing, permission alternatives, retries, large text and landscape. Release excludes those injection branches. Actual permission prompts, live orientation, autofocus/exposure and receipt sharpness require the physical test above; an unsigned iPhone SDK build establishes compilation, not hardware capture. Evidence: guided camera validation.
