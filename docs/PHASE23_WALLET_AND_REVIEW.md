# Phase 23 · Wallet, reading, and review

## P23-01 · Wallet hierarchy

The owner approved the Paper First layout with the Leather Pocket material. The paper previews put merchant and total together, with the purchase date and up to two real item lines below. Older slips keep their item lines as they come out of the pocket. The newest receipt has a larger merchant and stronger amount. A smaller period marker leads to its purchase overview, with the receipt count available to VoiceOver. The tighter month spacing leaves less unused paper between periods.

The leather face uses the approved deeper brown and more visible stitching. The softened atmospheric lighting gives the paper more contrast and stays continuous as the Wallet opens its reader. The empty artwork uses the same leather face. Search and filters sit in the top-right toolbar. The import button sits below the pocket.

## Verification

Nine targeted unit cases passed for grouping, scroll projection, section feedback, bounded rendering, and departure geometry. The iPhone 15 Pro Simulator covered 10- and 200-receipt wallets, opening at the newest section, scrolling older receipts, returning to the same height, and restoring the Wallet after search. The native elastic-stack test measured visible cards after moving off the scroll boundary. The iPhone 13 mini Simulator passed the largest text with Reduce Motion, the short-paper pocket checks, and the full-swipe archive/delete flow. The unsigned iPhone Release build passed. Installed-device behavior remains pending.

## P23-02 · Wallet-to-reader handoff

The reader opens from the tapped preview's displayed position. The paper and its neighbors track the Wallet coordinate space as the bars change. Returning from farther down a receipt starts from the last displayed paper position and restores the selected receipt, neighboring paper, and pocket together. A fixed viewport fade keeps the moving paper clear of the status bar. Saved receipt details can appear while the original photo loads.

On the iPhone 15 Pro Simulator, both standard and Reduce Motion UI tests opened an older receipt, scrolled its 31 items to the total above the edit controls, and returned the selected receipt, adjacent receipt, and pocket to within three points of their original positions. In the normal-motion recording, white receipt paper entered the sampled status-bar area in 9 of 24 captured frames before the fix and 0 of 27 after it, using the same 0.4-second window around Back. This is one recorded route with fictional receipts.

All six targeted UI cases and 37 unit cases passed, including the short stack, search, return reminders, accessibility, and interrupted edit persistence. The unsigned iPhone Release build passed. Physical-device verification remains pending.

## P23-03 · Review on the recognized receipt

New imports with recognized content begin on the receipt itself, including when a merchant, date, currency, item, or summary amount is missing. The first blocking issue has a shortcut above the paper so an issue near the end of a long receipt stays reachable. Outstanding fields carry a visible marker and open the matching editor. Suggested checks stay collapsed until opened. Edit fields opens the full form and Back to receipt returns to the paper. If nothing was recognized, manual entry starts directly in the form. Previously saved receipts retain their existing full editing and recovery flow.

The focused editors still compare against the original and apply changes explicitly. Finish and Save draft follow the existing reconciliation and draft rules. Missing currency marks the currency itself, while recognized amounts remain visible and validation waits for the selected currency's scale.

Nine targeted UI tests and 38 unit tests passed. The Simulator covered clean and partial recognition, direct field correction and cancellation, comparison with the original at the same scroll position, manual fallback, draft recovery, and saved receipt editing. Light and dark captures were inspected. The unsigned iPhone Release build passed. Physical-device verification remains pending.

## Next steps

- P23-04 · Refine search result highlights, return position, and the hierarchy of split assignments and completed totals.
