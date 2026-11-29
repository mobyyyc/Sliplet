# Phase 21 · Give saved receipts a next action

## P21-01 · Product decision

Sliplet has a broad personal workflow. It can capture or import a receipt, read it with a chosen method, save the original, find an item across receipts, compare recorded prices, split a bill and export an encrypted backup. Phase 19 reduced the steps for saved drafts and filtered search. Phase 20 added recovery for interrupted edits. These changes improve an existing job. The open product question is what makes a person choose Sliplet for the next receipt.

This is a recommendation about where to invest the next phase. The project has owner feedback and simulator results. It has yet to measure how often a saved receipt later helped with a real purchase decision, and this audit does not establish demand or retention. [Original product question](ORIGINAL_PROJECT_BRIEF.md#64-final-mvp-question) · [Phase 19 verification](PHASE19_EVERYDAY_WORKFLOWS.md#p19-04--combined-verification) · [Edit recovery](PHASE20_EDIT_RECOVERY.md#p20-02--local-edit-recovery)

| Opportunity | What it changes | Decision |
| --- | --- | --- |
| One return reminder attached to a receipt | A saved receipt can remind the owner to act and take them straight back to their proof. This reuses the saved receipt, original image and app lock. | First experiment. |
| Faster import from Photos or Files | Saves a trip into the Wallet when a receipt already exists outside Sliplet. Value depends on how often people keep uncaptured receipts there. | Next candidate if everyday use exposes a capture backlog. |
| Monthly spending, more categories or general AI help | Extends the existing purchase overview or adds a broader job with more UI and data-handling work. | Defer until real use points to a specific missing question. |

Return reminders already exist in receipt apps. Apple Reminders also supports attaching photos and adding dates. The proposed benefit is setting up the reminder from a receipt that already exists, then opening that exact receipt and its original image when needed. Competitor listings establish the features they advertise. They do not establish usage or market demand. [Return Wallet App Store listing](https://apps.apple.com/ca/app/return-wallet-receipt-tracker/id6827228867) · [StoreProof App Store listing](https://apps.apple.com/us/app/receipt-warranty-storeproof/id6772560088) · [Apple Reminders guide](https://support.apple.com/en-us/102484)

## Existing product boundaries

- Receipt detail exposes **Original**, the formatted receipt share, and organization actions. **Original** displays the captured image and printed-text view. The share action exports the rendered receipt, which remains distinct from the captured original. [Detail actions](../Sliplet/UI/ReceiptHome.swift) · [Original viewer](../Sliplet/UI/ReceiptSourceView.swift) · [Share view](../Sliplet/UI/ReceiptShareView.swift)
- Item search, archive recovery and purchase history already lead back to stored receipts. Reuse those identities and the existing detail reader. A return reminder should eliminate a repeat search at the time of the reminder.
- A quick mobile journey is the first gate. The experiment does not require an onboarding change, a new home tab, an account, a cloud service or a merchant-policy catalog.

## P21-01 · Evidence baseline

On November 28, 2026, an isolated iPhone 15 Pro Simulator running iOS 27.0 exercised the existing paths at `0d01784` with fictional receipts. The counts describe the direct path to the original image. Fixture setup, automation focus taps, the optional share preview and return navigation sit outside these counts.

| Starting point | Actions to the original | Verified behavior |
| --- | --- | --- |
| Wallet, with the item name known | 3 taps and 1 query entry | Search, select the matching receipt, open **Original**. The long reader reached its total and returned to the same search query. |
| Archived-only match at the empty search state | 3 taps | Tap **Include archived**, select the result, open **Original**. Returning kept the item query, merchant filter and selected result. |
| Current receipt, with a prior instance of the item in history | 4 taps | Open the item, **Purchase history**, the older entry and **Original**. The older receipt highlights the right item and return preserves the entry and item position. |

This establishes a working target for a reminder to open. Record the setup taps and date entry separately from retrieval in P21-03. The notification path succeeds if it opens the correct detail without retyping the query. Keep real device permission, delivery, interruption and usage conclusions separate from this Simulator baseline.

## Next steps

| Task | Work and acceptance |
| --- | --- |
| P21-02 · Prototype one return reminder | In a saved receipt's options, open **Set return reminder**. Pick and confirm a date supplied by the user. Display the date on that receipt only when it exists. Schedule at most one optional local notification for that receipt. Open the existing receipt from the notification after app unlock, with Original still one tap away. Edit or remove the reminder in the same place. Start with receipt-level linkage and one reminder. |
| P21-03 · Test the complete loop | Compare against the existing route from Wallet to Original. Aim for one tap from a delivered reminder to receipt detail, plus one tap to Original and any required authentication. Test permission denial, a changed date, deletion, archive, expiry, locked delivery and app relaunch. Keep a saved date available in the receipt if the user declines notification permission. |
| P21-04 · Decide whether to expand | During personal use, record actual times when the owner set a reminder and whether it helped them act or retrieve proof. A successful simulated notification verifies behavior. A real instance of avoiding a missed deadline or finding the right proof is the first indication of value. Consider item-level dates, refund follow-up, or a Home entry only if use exposes that need. Revisit faster capture if saving existing photos proves to be the bigger obstacle. |

Use a generic lock-screen message and keep the receipt link opaque. Load the receipt after the current authentication check. Request notification permission when the user chooses to enable a reminder. The owner supplies the date from the receipt or store policy. Sliplet makes no eligibility claim. Date editing and record deletion must reconcile registered notifications. Export and restore behavior for the dates should be explicitly verified before expanding the feature. iOS supports local date-based requests and cancellation by identifier. [Apple local notifications documentation](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app) · [Apple notification permission guidance](https://developer.apple.com/documentation/usernotifications/asking-permission-to-use-notifications)

## P21-02 · Return reminder prototype

Open a saved receipt and choose **Set return reminder** from its options. **Return by** uses the date the owner confirms. **Notify me** is on initially and can be turned off. Sliplet proposes 9 a.m. the day before the deadline, or 9 a.m. on the deadline if the earlier time has passed. The form shows the proposed time and allows a date-only save when no future reminder time is available. The saved **Return by** row and the options menu both reopen the editor. Removing the reminder also removes its date.

The date is encrypted locally alongside the saved receipt, independently of its official revision and split. The first prototype keeps reminders on this installation. Portable receipt backups contain the saved receipts and originals. Only an explicit save with a future notification time can request permissions. A denied or failed notification leaves the confirmed date available. A generic notification carries an opaque token, and Sliplet resolves it to a saved receipt only after the scene is active and the app is unlocked. An open editor or sheet delays notification navigation until it is safe to open the receipt. Editing replaces the old token, while removal and receipt deletion clear scheduled notifications. On activation, Sliplet reconciles pending notifications with the saved dates.

The Simulator interface verified saving a date with notifications off, retaining the date when scheduling was unavailable, opening the original and removing the date. Search return and locked-content regression tests passed. The unit run recorded 58 passes and one hardware-only skip. The new cases verify the notification time, generic notification payload and opaque token, denied scheduling, protected routing, stale token invalidation and deletion cleanup. The unsigned iPhone Release build passed. Physical notification delivery and tapping through Face ID remain unverified.

## P21-03 · Device walkthrough skipped

The owner skipped the physical iPhone walkthrough. The Simulator results above remain the verification record. P21-04 remains a decision based on personal use.
