import Foundation

/// Only the refund owns the link. The original asset ID ties it to the same evidence after restore.
struct ReceiptRefundLink: Codable, Equatable, Sendable {
    let purchaseID: UUID
    let purchaseAssetID: UUID

    init(purchase: ReceiptRecord) {
        purchaseID = purchase.id
        purchaseAssetID = purchase.asset.id
    }

    func matches(_ purchase: ReceiptRecord) -> Bool {
        purchaseID == purchase.id && purchaseAssetID == purchase.asset.id
    }

    static func isPurchase(_ receipt: ReceiptRecord) -> Bool {
        receipt.refundLink == nil && receipt.positiveRefundConfirmed != true &&
            (receipt.current.fields.total?.minorUnits ?? 0) > 0 &&
            ReceiptCompletion.isComplete(receipt)
    }

    static func canLink(_ refund: ReceiptRecord, to purchase: ReceiptRecord, confirmPositive: Bool = false) -> Bool {
        guard refund.id != purchase.id, refund.asset.sha256 != purchase.asset.sha256,
              let amount = refund.current.fields.total, amount.minorUnits != 0,
              amount.currency == purchase.current.fields.total?.currency else { return false }
        guard confirmPositive ? refund.needsPositiveRefundConfirmation : (refund.purchaseOverviewTotal?.minorUnits ?? 0) < 0 else {
            return false
        }
        return isPurchase(purchase) && ReceiptCompletion.isComplete(refund)
    }

    /// Omit the roll-up when evidence changed, repeats, or cannot be represented exactly.
    static func totalRefunded(_ refunds: [ReceiptRecord], for purchase: ReceiptRecord) -> ReceiptMoney? {
        guard !refunds.isEmpty, let currency = purchase.current.fields.total?.currency else { return nil }
        var total = ReceiptMoney(minorUnits: 0, currency: currency)
        var images = Set<Data>()
        for refund in refunds {
            guard refund.refundLink?.matches(purchase) == true, canLink(refund, to: purchase),
                  images.insert(refund.asset.sha256).inserted, let amount = refund.purchaseOverviewTotal,
                  let next = try? total.subtracting(amount) else { return nil }
            total = next
        }
        return total
    }
}

extension ReceiptRecord {
    var needsPositiveRefundConfirmation: Bool {
        (current.fields.total?.minorUnits ?? 0) > 0 && positiveRefundConfirmed != true
    }

    /// The original fields keep their printed sign, including in the receipt viewer.
    var purchaseOverviewTotal: ReceiptMoney? {
        guard let total = current.fields.total else { return nil }
        guard total.minorUnits > 0 else { return total }
        if positiveRefundConfirmed == true {
            return ReceiptMoney(minorUnits: -total.minorUnits, currency: total.currency)
        }
        // A linked refund edited from negative to positive needs explicit confirmation.
        return refundLink == nil ? total : nil
    }
}

enum ReceiptRefundChange: Sendable {
    case link(to: ReceiptRecord, confirmPositive: Bool = false)
    case unlink
    case treatAsPurchase

    var purchaseID: UUID? {
        guard case .link(let purchase, _) = self else { return nil }
        return purchase.id
    }
}

enum ReceiptRefundLinkError: LocalizedError {
    case alreadyLinked, isOriginalPurchase, incompatible

    var errorDescription: String? {
        switch self {
        case .alreadyLinked: "This refund receipt is already linked to a purchase."
        case .isOriginalPurchase: "This receipt is already the original purchase for a linked refund."
        case .incompatible: "Choose a finished refund receipt in the purchase currency and confirm any positive total."
        }
    }
}
