# Phase 40 · Proof of purchase

## P40-01 · Entry points and output audit

| Starting point | Before | Decision |
| --- | --- | --- |
| Detail, review, search result, split | Original evidence opened a photo or PDF and recognized text | Keep one-tap Original. Retain search highlights and the caller's return position. |
| History and price comparison | A separate viewer showed only the image or PDF | Use the same original and printed-text controls. Keep navigation local to the purchase and load by its receipt ID. |
| Detail and purchase history | Share receipt exported a rendered PNG of current values | Identify the preview as Digital receipt. Keep the draft warning, zoom, Photos and system share sheet. |
| Selected search results | Export opened a reimbursement package | Use Export ZIP with the same icon and hint as the tag route. Keep selection on return. |
| Tag filter | Export reimbursement package | Use Export ZIP and retain the filtered scope. Preview the receipt count, totals per currency, missing amounts and review warnings before saving. |

The digital receipt uses edited values and the Sliplet layout. The source viewer reads the original bytes. Printed text can include recognition errors. ZIP contains Expenses.csv and original files readable by anyone with the archive. No tap on Original exports a file. Split summaries and encrypted backups have different audiences and stay separate.

## P40-02 to P40-05 · Sharing a copy

The share preview starts with a digital PNG. Open the title menu to choose a paginated digital PDF or Original. Uncovered originals keep their exact bytes, including any metadata. A missing original fails visibly. The preview uses the outgoing image or PDF. Switching formats explicitly discards covers after confirmation.

Choose Hide details to draw rectangles. Zoom, move, resize or undo before applying. The export paints opaque pixels into a new bitmap before encoding a PNG or PDF. Covered PDF copies have no original text layer. Check the result before sharing. Covers only apply to this single export and do not persist.

Export from a selection or tag opens ZIP + CSV or Combined PDF. Combined PDF prints original content in report order. It processes one source at a time, checks receipt revisions and page count, and uses protected temporary storage. Bulk formats include all visible details. Use individual masked copies when redaction is needed.

## P40-06 to P40-09 · After purchase

Open a saved item, then Returns & warranty. Set dates manually. The optional pickers start at 30 days and one year from purchase, or from today if undated. These are editable suggestions, never inferred store terms. Save commits the item change. Back discards it.

Kept, Partially returned and Returned are manual states. Use notes for quantities. A refund must already be linked to the purchase. The item references that document and its original asset. This never allocates money or changes totals. Fully returned items leave the upcoming list and stop notifying. Wallets shows the next due date and opens the existing deadlines list. Past item dates remain available on the item.

Item metadata belongs to the encrypted receipt and uses stable line IDs. Revision conflicts reject stale edits. Unavailable lines do not produce alerts. A notification opens the receipt after unlock and contains no purchase details. Permission failure leaves dates saved. Encrypted backup and Recently Deleted recovery keep dates and notes with alerts off. Legacy receipts decode with no item metadata. This phase adds no cloud synchronization of these fields.

## P40-10 · Acceptance

Use fictional inputs in ReceiptShareTests, ReceiptReimbursementTests, ReceiptReturnReminderTests and ReceiptBackupTests. Exercise the system share sheet, PDF preview, drawing a mask, native Files save and cancel, selection retention, saved item dates, Wallets navigation and large text in T05Workflow. The long-receipt case covers 500 items under the existing bitmap limit. A document exceeding that limit can still use Original. Device timing, notification delivery and manual VoiceOver review remain separate from simulator coverage.
