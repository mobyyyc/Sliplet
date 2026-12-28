# Phase 42 · Premium Polish

Keep the wallet as the first screen. Preserve capture, local review, optional online reading and the existing storage model.

| Task | Implementation | Acceptance check |
| --- | --- | --- |
| P42-01 · Visual consistency | Use the same scaled symbol tile for settings and supporting rows. Use system text styles and wrap long labels. | Check row alignment at regular size and the largest accessibility size. |
| P42-02 · Glass and contrast | Keep the Wallets capsule at 28 pt with a minimum 44 pt hit target. Use a solid surface with a visible border for reduced transparency or increased contrast. | Verify active and idle controls in light and dark appearances. |
| P42-03 · Wallet motion | Reuse the neighbor lookup during continuous pans, retain independent edge resistance when reversing a flight, skip unchanged offsets and tie paging ticks to active motion. | Exercise interruption, reversal, cancellation, reduced motion, elastic scrolling and haptic preferences. |
| P42-04 · Feedback | Share loading typography across opening, drafts, overview and original viewers. Offer in-place retry in search and purchase history. Cancel stale image loads across privacy changes. | Open an original and return to filtered results. Exercise unavailable files separately before release. |
| P42-05 · Settings | Group haptics and AI under Preferences, preserve Privacy & data and remove the single-row About heading. | Open wallet information, check AI status and toggle haptics across launches. |
| P42-06 · First launch | Highlight the first scan in black and white, keep sample reading optional and reduce artwork on short screens. Hide decorative artwork at accessibility sizes. | Check both color schemes, sample reading and saving, and keyboard recovery at maximum type size. |
| P42-07 · Store preparation | Include the app-only preferences reason in the privacy manifest and prepare listing copy and a review route. | Inspect the built Release bundle. Complete the device and publication checks below separately. |

## Store listing draft

**Name** Sliplet

**Subtitle** Your personal receipt wallet

**Description**

Save a receipt with your camera, Photos or Files. Check the details against the original, then find a purchase by store or item. Keep unfinished scans for later and return to the original when you need proof of purchase.

Organize receipts in wallets, revisit item prices and keep track of return deadlines. Explore your year in receipts from Purchase overview.

Read receipts on your device or connect your own supported AI provider. Online reading sends approved images to the selected provider and may cost extra. Export an encrypted backup to keep a separate copy.

**Keywords** scan,shopping,returns,warranty,proof,purchase,archive,expenses,refund

**Review route** On a fresh install, choose Try a sample receipt. Review the original, finish saving, then open the saved paper. Verify search and return navigation. No external AI key is needed for this path.

**Screenshot sequence** Use a fictional wallet with a saved receipt, a search result with its original, item history and the annual archive. Exclude private receipts, provider details and debugging controls.

## Release checks still open

- On a separately authorized phone, record a two-way pan, interrupted settle, rapid section crossings and a long scroll. Compare frame hitches and allocations against the prior build with the same data. Verify a single tactile tick per page change and silence when disabled. Simulator timings cannot establish physical feedback or sustained frame rate.
- Run VoiceOver and increase contrast on hardware. Check original retry with a recoverable file error and lock the app during a retry.
- Confirm the public support and privacy URLs, privacy disclosures for optional provider transfers, backup behavior, camera usage text and extension manifests. Reconcile the signed archive with the [Apple API reason list](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons). CA92.1 covers preferences private to this app.
- Check signing, archive validation, age rating, distribution territories, screenshots and review notes before submission. Do not advertise live cloud sync. No upload or publication is part of this phase.
