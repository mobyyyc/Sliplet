import Foundation

struct ShoppingList: Codable, Equatable, Sendable {
    struct Item: Identifiable, Codable, Equatable, Sendable {
        let id: UUID
        var name: String
        var quantity: Int
        var checked: Bool

        init(id: UUID = UUID(), name: String, quantity: Int = 1, checked: Bool = false) {
            self.id = id
            self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            self.quantity = quantity
            self.checked = checked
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

    private(set) var items: [Item] = []

    var isValid: Bool {
        Set(items.map(\.id)).count == items.count && items.allSatisfy(\.isValid)
    }

    mutating func apply(_ change: Change) {
        switch change {
        case .insert(let item, let position):
            guard !items.contains(where: { $0.id == item.id }) else { return }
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
