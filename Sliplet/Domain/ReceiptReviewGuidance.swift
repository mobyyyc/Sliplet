import Foundation

/// Optional comparison and correction guidance alongside the finish requirements.
struct ReceiptReviewGuidance: Identifiable, Equatable, Sendable {
    enum Target: Hashable, Sendable { case receipt, currency, date, subtotal, total, line(UUID), source }
    let id: String
    let title: String
    let message: String
    let target: Target
    let sourceLineIDs: [UUID]
    let requiresCorrection: Bool


    static func forLine(_ line: EditableReceiptLine) -> Self {
        Self(id: "line-" + line.id.uuidString, title: "Line details", message: "Compare this line with the original receipt.",
             target: .line(line.id), sourceLineIDs: line.sourceLineIDs, requiresCorrection: true)
    }

    func rereadFields(lineID: UUID?) -> [ReceiptAssistedField] {
        switch target {
        case .receipt: [.merchant]
        case .currency: []
        case .date: [.date]
        case .subtotal: [.subtotal, .total]
        case .total: [.total, .subtotal]
        case .line, .source: lineID == nil ? [] : [.amount, .description, .quantity]
        }
    }

    private static var encoder: JSONEncoder { let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys; return encoder }
    func signature(in draft: ReceiptReviewDraft) -> String {
        switch target {
        case .date: return draft.date
        case .subtotal: return draft.currency + "|" + draft.subtotal + "|" + String(draft.subtotalNotPrinted) + "|" + draft.total
        case .total: return draft.currency + "|" + draft.total + "|" + draft.subtotal + "|" + String(draft.subtotalNotPrinted)
        case .receipt, .currency: return draft.merchant + "|" + draft.date + "|" + draft.currency
        case .line(let id):
            return draft.currency + "|" + (draft.lines.first { $0.id == id }.flatMap { try? Self.encoder.encode($0).base64EncodedString() } ?? "removed")
        case .source:
            // An unassigned row could be added or attached to any purchase. Any line edit reopens its check.
            return draft.currency + "|" + ((try? Self.encoder.encode(draft.lines).base64EncodedString()) ?? "")
        }
    }
    func isChecked(in draft: ReceiptReviewDraft) -> Bool {
        guard !requiresCorrection, let saved = draft.guidanceChecks?[id] else { return false }
        return saved == signature(in: draft)
    }
    static func checks(draft: ReceiptReviewDraft, extraction: ReceiptExtraction?, reconciliation: ReceiptReconciliation? = nil) -> [Self] {
        var result: [Self] = []
        func append(_ id: String, _ title: String, _ message: String, _ target: Target, _ ids: [UUID] = [], required: Bool = true) {
            result.append(Self(id: id, title: title, message: message, target: target, sourceLineIDs: ids, requiresCorrection: required))
        }
        let merchantMissing = draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let currency = ExactInput.currency(draft.currency)
        let scale = currency?.minorUnitScale ?? 2
        if merchantMissing {
            append("receipt", "Complete receipt details", "Check the merchant and currency against the original.", .receipt)
        } else if currency == nil {
            append("currency", "Choose the currency", "Check the currency printed on the original.", .currency)
        }
        if ExactInput.date(draft.date) == nil { append("date", "Choose the printed date", "Use the purchase date, including the printed year.", .date) }
        if (draft.subtotal.isEmpty && !draft.subtotalNotPrinted)
            || (!draft.subtotal.isEmpty && currency != nil && ExactInput.money(draft.subtotal, scale: scale) == nil) {
            append("subtotal", "Check the subtotal", "Enter the printed subtotal, or confirm it is not printed.", .subtotal)
        }
        if draft.total.isEmpty || (currency != nil && ExactInput.money(draft.total, scale: scale) == nil) {
            append("total", "Enter the printed total", "Use the receipt total, not tender, change or savings.", .total)
        }
        for (index, line) in draft.lines.enumerated() {
            let amount = ExactInput.money(line.amount, scale: scale)
            if line.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || line.amount.isEmpty
                || (currency != nil && amount == nil)
                || (currency != nil && !line.editableUnitPrice.isEmpty && ExactInput.money(line.editableUnitPrice, scale: scale) == nil)
                || (!line.quantity.isEmpty && ExactInput.decimal(line.quantity) == nil)
                || (line.kind == "discount" && (amount ?? 0) > 0) {
                append("line-" + line.id.uuidString, "Check line \(index + 1)", "Check the description, printed amount, quantity and unit price. Discounts are negative; unknown quantities stay blank.", .line(line.id), line.sourceLineIDs)
            }
        }
        if draft.lines.isEmpty { append("purchases", "Add missing purchases", "Read each purchase from the original; recognition may have missed lines.", .source) }
        func summaryTarget(_ ids: [UUID]) -> Target? {
            let labels = (extraction?.rawOCR ?? []).filter { ids.contains($0.id) }
                .compactMap { ReceiptParser.summaryLabel($0.text)?.kind }
            guard !labels.isEmpty else { return nil }
            return labels.allSatisfy { $0 == .subtotal } ? .subtotal : .total
        }
        // Group warnings by action and linked line, conserving every issue source ID while avoiding header-by-header alerts.
        var groups: [Self] = []
        for issue in extraction?.issues ?? [] {
            let title: String, message: String, target: Target
            switch issue.code {
            case "apple_merchant_review":
                title = "Check the merchant"; message = "Apple Intelligence selected this name from the receipt header."; target = .receipt
            case "apple_pair_review":
                title = "Check the matched price"; message = "Apple Intelligence paired this item with a printed amount. Compare both with the original."; target = .source
            case "merchant_conflicting":
                title = "Verify the merchant"; message = "Different store names were read. Compare the receipt header and choose the merchant shown there."; target = .receipt
            case "currency_conflicting":
                title = "Verify the currency"; message = "Different currencies were read. Choose the printed currency; a default is not proof of what was printed."; target = merchantMissing ? .receipt : .currency
            case "negative_summary_check_source":
                title = "Check the signed summary"; message = "A negative summary amount was read. Check its label and sign in the original; do not remove the sign to make the numbers match."; target = summaryTarget(issue.sourceLineIDs) ?? .total
            case "date_order_check", "date_conflicting", "date_ambiguous":
                title = "Verify the printed date"; message = "Check the year and month/day order. Recognition found uncertain date evidence."; target = .date
            case "subtotal_conflicting":
                title = "Verify the printed subtotal"; message = "More than one subtotal was read. Compare the printed subtotal."; target = .subtotal
            case "summary_math_review", "card_total_review":
                title = "Compare the printed total"; message = "Check the printed total against the highlighted rows. A payment may cover only part of the purchase."; target = .total
            case "tax_rate_review", "tax_summary_review":
                title = "Verify the printed tax"; message = "Compare the tax lines and check that the tax summary is counted only once."; target = .source
            case "sale_amount_review":
                title = "Verify the sale amount"; message = "This slip shows a transaction amount. Confirm it covers the full purchase."; target = .total
            case "total_conflicting", "summary_amount_ambiguous":
                title = "Verify printed totals"; message = "The summary amounts are uncertain. Compare subtotal and total with the original."; target = summaryTarget(issue.sourceLineIDs) ?? .total
            case "quantity_association_check", "quantity_association_uncertain":
                title = "Check quantity and line amount"; message = "Check which item this quantity belongs to. Use the printed extension; leave unknown quantities blank."; target = .source
            case "adjustment_sign_check":
                title = "Check the adjustment"; message = "Verify whether this is a discount, tax or fee and check its printed sign."; target = .source
            case "unpriced_source_row":
                title = "Check unassigned text"; message = "Some text has no linked amount. Check for a missing purchase or wrapped description; store headers need no purchase."; target = .source
            case "amount_unparsed_check_source":
                if let summary = summaryTarget(issue.sourceLineIDs) {
                    title = "Check the printed summary"; message = "The printed summary amount could not be read. Compare its label, digits and sign with the original."; target = summary
                } else {
                    title = "Check unassigned amounts"; message = "Check the printed item and its full line amount. A unit price must not replace a missing line amount."; target = .source
                }
            case "unpaired_amount", "item_amount_ambiguous", "extension_missing":
                title = "Check unassigned amounts"; message = "Check the printed item and its full line amount. A unit price must not replace a missing line amount."; target = .source
            case "geometry_incomplete": continue // Source viewer truthfully explains missing coordinates.
            default: continue
            }
            let originalLines = (extraction?.fields.items.map { ($0.id, $0.sourceLineIDs) } ?? [])
                + (extraction?.fields.adjustments.map { ($0.id, $0.sourceLineIDs) } ?? [])
            let linked = originalLines.first { !Set($0.1).isDisjoint(with: issue.sourceLineIDs) }
            // Corrections can attach previously unassigned evidence. Keep its group identity stable.
            let linkedID = linked?.0
            let eligibleID = linkedID.flatMap { id in draft.lines.contains { $0.id == id } ? id : nil }
            let actualTarget = target == .source && issue.code != "unpriced_source_row" ? eligibleID.map { Target.line($0) } ?? target : target
            let targetKey = target == .source && issue.code != "unpriced_source_row" ? linkedID?.uuidString ?? "source" : (target == .subtotal ? "subtotal" : "source")
            let key = "evidence-" + title + "-" + targetKey
            if let i = groups.firstIndex(where: { $0.id == key }) {
                let old = groups[i]
                groups[i] = Self(id: key, title: title, message: message, target: actualTarget,
                    sourceLineIDs: Array(Set(old.sourceLineIDs + issue.sourceLineIDs)).sorted { $0.uuidString < $1.uuidString }, requiresCorrection: false)
            } else {
                groups.append(Self(id: key, title: title, message: message, target: actualTarget,
                    sourceLineIDs: issue.sourceLineIDs, requiresCorrection: false))
            }
        }
        // Missing fields and their extraction warning lead to one editor, with
        // the warning's evidence retained instead of a duplicate unhighlighted task.
        for group in groups {
            if let i = result.firstIndex(where: { $0.target == group.target && $0.requiresCorrection }) {
                let required = result[i]
                result[i] = Self(id: required.id, title: required.title,
                    message: required.message + "\n" + group.message, target: required.target,
                    sourceLineIDs: Array(Set(required.sourceLineIDs + group.sourceLineIDs)).sorted { $0.uuidString < $1.uuidString },
                    requiresCorrection: true)
            } else { result.append(group) }
        }
        // Vision confidence is a review hint, never a probability or an edit.
        if let extraction {
            let original = extraction.readingEvidence.flatMap {
                $0.outcome == .correctionSelected ? $0.baseline.lines : nil
            }
            if let original, !result.contains(where: { $0.target == .receipt }) {
                let ids = zip(original, extraction.rawOCR).compactMap { old, new in
                    old.text != new.text && ReceiptParser.merchant(new.text) != nil ? new.id : nil
                }
                if !ids.isEmpty {
                    append("merchant-reread", "Check the merchant", "A second reading identified the store. Compare it with the header.",
                           .receipt, ids, required: false)
                }
            }
            let weak = extraction.rawOCR.enumerated().compactMap { index, line -> ReceiptOCRLine? in
                let previous = original.flatMap { $0.indices.contains(index) ? $0[index] : nil }
                let priorScore = previous?.text == line.text ? previous?.engineConfidence : nil
                guard min(priorScore ?? 1, line.engineConfidence ?? 1) < 0.5,
                      !ReceiptParser.monetaryTokens(line.text).isEmpty else { return nil }
                return line
            }
            if !weak.isEmpty {
                let weakIDs = Set(weak.map(\.id))
                var covered = Set(result.map(\.target))
                for line in draft.lines where !weakIDs.isDisjoint(with: line.sourceLineIDs) {
                    guard covered.insert(.line(line.id)).inserted else { continue }
                    append("weak-price-" + line.id.uuidString, "Check the line amount",
                           "The printed amount was hard to read. Compare its digits and sign with the original.",
                           .line(line.id), line.sourceLineIDs, required: false)
                }
                for observation in weak {
                    guard let label = ReceiptParser.summaryLabel(observation.text) else { continue }
                    let target: Target = label.kind == .subtotal ? .subtotal : .total
                    guard covered.insert(target).inserted else { continue }
                    append(target == .total ? "weak-total" : "weak-subtotal",
                           target == .total ? "Check the total" : "Check the subtotal",
                           "Compare the amount with the original, even if the numbers add up.",
                           target, [observation.id], required: false)
                }
            }
        }
        if let difference = (reconciliation ?? draft.reconciliation).difference, difference != 0 {
            append("difference", "Check the difference", "Compare every purchase and adjustment with the original. Matching totals alone never confirms accuracy.", .total)
        }
        return result
    }
}


/// Permit fixing one typed error without making unrelated existing errors block progress.
/// New or changed typed values must be valid (or deliberately blank); Save draft remains stricter.
enum ReceiptFocusedCorrection {
    static func canApply(_ input: ReceiptReviewDraft, replacing baseline: ReceiptReviewDraft) -> Bool {
        guard (try? input.validateAssistedReadings()) != nil else { return false }
        if input.date != baseline.date && !input.date.isEmpty && ExactInput.date(input.date) == nil { return false }
        if input.currency != baseline.currency && !input.currency.isEmpty && ExactInput.currency(input.currency) == nil { return false }
        let scale = ExactInput.currency(input.currency)?.minorUnitScale ?? 2
        for (value, old) in [(input.subtotal, baseline.subtotal), (input.total, baseline.total)] {
            if value != old && !value.isEmpty && ExactInput.money(value, scale: scale) == nil { return false }
        }
        for line in input.lines {
            let old = baseline.lines.first { $0.id == line.id }
            if line.editableUnitPrice != old?.editableUnitPrice && !line.editableUnitPrice.isEmpty && ExactInput.money(line.editableUnitPrice, scale: scale) == nil { return false }
            if line.amount != old?.amount && !line.amount.isEmpty && ExactInput.money(line.amount, scale: scale) == nil { return false }
            if line.quantity != old?.quantity && !line.quantity.isEmpty && ExactInput.decimal(line.quantity) == nil { return false }
        }
        return true
    }
}
