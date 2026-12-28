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

## Next decisions

- P40-02 adds source sharing to the existing preview. Select the original photo or PDF explicitly, with the actual outgoing content visible. Never silently substitute a rendered receipt. Keep cancelled previews and locked sessions private.
- P40-03 adds PDF generation and readable long-receipt pagination. Preserve an imported PDF when sharing the original.
- P40-04 adds combined PDF beside ZIP and keeps the selected or filtered scope.
- P40-05 adds irreversible masking on the exported copy only. Do not include an unmasked source or hidden text in that copy.
- P40-06 through P40-10 cover warranties, returns, deadlines, recovery and acceptance. No new home control.
