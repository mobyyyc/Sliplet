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
        receipt.refundLink == nil && (receipt.current.fields.total?.minorUnits ?? 0) > 0 &&
            ReceiptCompletion.isComplete(receipt)
    }

    static func canLink(_ refund: ReceiptRecord, to purchase: ReceiptRecord) -> Bool {
        guard refund.id != purchase.id, refund.asset.sha256 != purchase.asset.sha256,
              let amount = refund.current.fields.total, amount.minorUnits < 0,
              amount.currency == purchase.current.fields.total?.currency else { return false }
        return isPurchase(purchase) && ReceiptCompletion.isComplete(refund)
    }

    /// Omit the roll-up when evidence changed, repeats, or cannot be represented exactly.
    static func totalRefunded(_ refunds: [ReceiptRecord], for purchase: ReceiptRecord) -> ReceiptMoney? {
        guard !refunds.isEmpty, let currency = purchase.current.fields.total?.currency else { return nil }
        var total = ReceiptMoney(minorUnits: 0, currency: currency)
        var images = Set<Data>()
        for refund in refunds {
            guard refund.refundLink?.matches(purchase) == true, canLink(refund, to: purchase),
                  images.insert(refund.asset.sha256).inserted, let amount = refund.current.fields.total,
                  let next = try? total.subtracting(amount) else { return nil }
            total = next
        }
        return total
    }
}

enum ReceiptRefundLinkError: LocalizedError {
    case alreadyLinked, incompatible

    var errorDescription: String? {
        switch self {
        case .alreadyLinked: "This refund receipt is already linked to a purchase."
        case .incompatible: "Choose a finished refund receipt with a negative total in the purchase currency."
        }
    }
}
