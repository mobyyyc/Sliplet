import Foundation

struct ShoppingList: Codable, Equatable, Sendable {
    struct Item: Identifiable, Codable, Equatable, Sendable {
        let id: UUID
        var name: String
        var quantity: Int
        var checked: Bool
        let purchase: PurchaseEndpoint?

        init(id: UUID = UUID(), name: String, quantity: Int = 1, checked: Bool = false,
             purchase: PurchaseEndpoint? = nil) {
            self.id = id
            self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            self.quantity = quantity
            self.checked = checked
            self.purchase = purchase
        }

        var isValid: Bool {
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && quantity > 0
        }
    }

    enum Change: Sendable {
        case insert(Item, at: Int)
        case edit(id: UUID, name: String, quantity: Int)
        case check(id: UUID, checked: Bool)
        case remove(id: UUID)
    }

    struct Selection: Sendable {
        let list: ShoppingList
        let itemID: UUID
    }

    private(set) var items: [Item] = []

    var isValid: Bool {
        let purchases = items.compactMap(\.purchase)
        return Set(items.map(\.id)).count == items.count
            && Set(purchases).count == purchases.count
            && items.allSatisfy(\.isValid)
    }

    func addingMissingItems(from incoming: ShoppingList) -> ShoppingList {
        var merged = self
        var ids = Set(items.map(\.id))
        var purchases = Set(items.compactMap(\.purchase))
        for item in incoming.items {
            guard !ids.contains(item.id) else { continue }
            if let purchase = item.purchase, !purchases.insert(purchase).inserted { continue }
            ids.insert(item.id)
            merged.items.append(item)
        }
        return merged
    }

    mutating func apply(_ change: Change) {
        switch change {
        case .insert(let item, let position):
            guard !items.contains(where: { $0.id == item.id || (item.purchase != nil && $0.purchase == item.purchase) }) else { return }
            items.insert(item, at: min(max(position, 0), items.count))
        case .edit(let id, let name, let quantity):
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            items[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            items[index].quantity = quantity
        case .check(let id, let checked):
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            items[index].checked = checked
        case .remove(let id):
            items.removeAll { $0.id == id }
        }
    }
}
