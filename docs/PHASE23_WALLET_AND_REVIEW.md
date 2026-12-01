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

## P23-04 · Search matches and split totals

Search keeps the native results list mounted behind the receipt. Returning reuses the previous position and aligns the tapped result if the viewport or data changed. The active filter bar has its own layout above the list so it remains tappable while scrolled. If a result disappears after an edit or organization action, the existing neighbor fallback still applies. A matched current item has a subtle mark on the paper and stays editable. Show on receipt jumps to that exact row, including on a long receipt. Matches found only in the original still open the original evidence.

The assignment screen puts the person's name and selection count together, keeps Select all unassigned available, and aligns item prices with their descriptions at standard text sizes. The completed view groups each person with their amount, followed by the receipt total and optional breakdown. Editing remains separate from copying and sharing a finalized split. Allocation, rounding, tax review and persistence still use the existing rules.

The iPhone 15 Pro Simulator returned a tapped result in a scrolled filtered search on a 500-receipt wallet to within four points of its previous position and opened the active filters directly from that position. Opening a result with the keyboard visible dismissed it and restored the query on return. A match near the end of a 31-item receipt scrolled into view, remained highlighted, and opened line details. The split checks covered bulk selection, undo, larger text and Reduce Motion, explicit tax allocation, and copy, share, and persistence after finalization. Fourteen targeted UI cases passed across the verification runs, including archive recovery and Purchase History. The search, split calculation, and split persistence unit suites passed all 45 checks. The unsigned iPhone Release build passed.

## Phase 23 device verification

Simulator work for all four Phase 23 tasks is complete. When the owner requests a phone update, check Wallet motion and long receipt return, paper-first import review, search position, and the completed split on the iPhone.
