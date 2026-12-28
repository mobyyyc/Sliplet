import Foundation

struct ReceiptItemCare: Codable, Equatable, Sendable {
    enum Status: String, Codable, CaseIterable, Sendable {
        case kept = "Kept", partial = "Partially returned", returned = "Returned"
    }

    let lineID: UUID
    var status: Status = .kept
    var warranty: ReceiptReturnReminder?
    var returns: ReceiptReturnReminder?
    var note: String?
    var refundID: UUID?
    var refundAssetID: UUID?

    var reminders: [ReceiptReturnReminder] {
        status == .returned ? [] : [returns, warranty].compactMap { $0 }
    }

    func matches(_ refund: ReceiptRecord) -> Bool {
        refund.id == refundID && refund.asset.id == refundAssetID
    }

    func validate() throws {
        guard self != Self(lineID: lineID),
              (refundID == nil) == (refundAssetID == nil), status != .kept || refundID == nil,
              warranty == nil || warranty?.isWarranty == true, returns?.isWarranty != true,
              note.map({ ReceiptOrganization.isValidNote($0) && ReceiptOrganization.normalizedNote($0) == $0 }) ?? true
        else { throw ReceiptValidationError.invalidEvidence }
        for value in [warranty, returns].compactMap({ $0 }) {
            guard !value.isHandled, status != .returned || value.notifyAt == nil,
                  value.notifyAt?.timeIntervalSince1970.isFinite != false else { throw ReceiptValidationError.invalidEvidence }
        }
    }
}

extension ReceiptRecord {
    func care(for id: UUID) -> ReceiptItemCare? {
        organization?.itemCare?.first { $0.lineID == id }
    }

    var itemReminders: [ReceiptReturnReminder] {
        guard let care = organization?.itemCare else { return [] }
        let ids = Set(current.fields.items.map(\.id))
        return care.filter { ids.contains($0.lineID) }.flatMap(\.reminders)
    }

    func validateItemCare() throws {
        guard let care = organization?.itemCare else { return }
        let ids = Set(revisions.flatMap { $0.fields.items.map(\.id) })
        let tokens = care.flatMap { [$0.warranty?.token, $0.returns?.token].compactMap { $0 } }
        guard !care.isEmpty, Set(care.map(\.lineID)).count == care.count,
              Set(tokens).count == tokens.count else { throw ReceiptValidationError.duplicateIdentifier }
        for entry in care {
            guard ids.contains(entry.lineID), entry.refundID != id else { throw ReceiptValidationError.invalidEvidence }
            try entry.validate()
        }
    }

    // Restore the user's dates without scheduling alerts on a different device.
    var withoutItemNotifications: Self {
        guard var entries = organization?.itemCare else { return self }
        var copy = self
        for i in entries.indices {
            entries[i].warranty?.notifyAt = nil
            entries[i].returns?.notifyAt = nil
        }
        copy.organization?.itemCare = entries
        return copy
    }
}

struct ReceiptItemDeadline: Identifiable {
    let receipt: ReceiptRecord
    let item: ReceiptLine
    let reminder: ReceiptReturnReminder
    var id: UUID { reminder.token }
    var title: String { reminder.isWarranty == true ? "Warranty ends" : "Return by" }

    static func upcoming(_ records: [ReceiptRecord], today: ReceiptDate) -> [Self] {
        let cutoff = ExactInput.dateText(today)
        var result: [Self] = []
        for record in records {
            guard let care = record.organization?.itemCare else { continue }
            let items = Dictionary(uniqueKeysWithValues: record.current.fields.items.map { ($0.id, $0) })
            for entry in care {
                guard let item = items[entry.lineID] else { continue }
                for reminder in entry.reminders where ExactInput.dateText(reminder.returnBy) >= cutoff {
                    result.append(Self(receipt: record, item: item, reminder: reminder))
                }
            }
        }
        return result.sorted { ExactInput.dateText($0.reminder.returnBy) < ExactInput.dateText($1.reminder.returnBy) }
    }
}
