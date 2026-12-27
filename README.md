# Sliplet

Sliplet is a native iOS receipt wallet. Import receipts, check each line against the original, and find purchases later by merchant, item, or code.

- Tap **+** to open the camera. Use Photos on the left or Files on the right to select existing receipts, including single-page PDFs in Files. The iOS share sheet also works.
- Read on device with Apple Vision or choose Gemini, OpenAI, Claude or a custom OpenAI-compatible vision server with your own API key and confirm the image before uploading.
- Organize receipts into wallets, add tags and notes, star favorites, split purchases, and export reimbursement packages.
- Set return reminders from receipt options, then find all deadlines and linked refund amounts in the wallet overview.
- Mark a return as handled to stop its notifications and keep it in the **Handled** section.
- Open **Refunds** on a purchase to link finished refund receipts in the same currency and see the refunded total. Choose **Positive totals** when a refund is printed without a minus sign.
- Open Settings → Storage to see local usage, review the largest originals, move selected receipts to Recently Deleted, or clear eligible temporary files.
- Recover a deleted receipt in Settings → Recently Deleted within 30 days. New backups omit deleted receipts. Restore them first to include them.
- Protect the app with Face ID and export password-encrypted backups from Settings. In Encrypted backups, check the last export or use Verify backup to check a file without restoring it.

## Run on iOS

Open `Sliplet.xcodeproj` in Xcode 27 and run the shared **Sliplet** scheme on an iPhone simulator running iOS 27. To run on a physical iPhone, select your development team in **Signing & Capabilities** and enable Developer Mode on the phone.

For Simulator testing, choose an explicit device ID from the first command.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun simctl list devices available
xcodebuild -project Sliplet.xcodeproj -scheme Sliplet \
  -destination 'platform=iOS Simulator,id=SIMULATOR-UUID' \
  -parallel-testing-enabled NO test
scripts/test-ui.sh SIMULATOR-UUID
```

`Sliplet/` contains the app, `ShareExtension/` handles incoming receipts, and `SlipletTests/` and `SlipletUITests/` hold the native test suites. Regenerate the fictional receipt images from the repository root with `xcrun swift scripts/make-synthetic-fixture.swift`.

## Try Sliplet offline

On an empty wallet, tap **Try a sample receipt**. Sliplet reads a bundled fictional receipt on device. Open **Original** to compare the result with the photo, confirm **Sample Corner Market** from the suggested receipt header, and tap **Finish** to save it.

Open the saved receipt’s menu to star it or add it to a new wallet. Tap the wallet title to see all wallets. Swipe horizontally on the title or the leather pocket to switch between them. Search still finds receipts across wallets.

## Project references

- [Product decisions](docs/PRODUCT.md) · [Task registry](TASKS.md) · [Progress log](PROGRESS.md)
- [Receipt import](docs/IMPORT_FLOW_UX.md) · [Search](docs/SEARCH.md) · [Splitting](docs/SPLITTING.md)
- [Encrypted storage](docs/STORAGE.md) · [App lock](docs/APP_LOCK.md)

Keep personal receipts, extracted data, and verification exports in ignored local paths such as `private-receipts/`. Historical evaluation tools, phase reports, and screenshots are available in Git at revision `e3c90e1`.
