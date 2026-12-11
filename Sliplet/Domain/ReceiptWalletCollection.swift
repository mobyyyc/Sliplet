import Foundation

enum ReceiptWalletScope: Hashable, Sendable, Identifiable {
    case all
    case favorites
    case collection(UUID)

    var id: String {
        switch self {
        case .all: "all"
        case .favorites: "favorites"
        case .collection(let id): id.uuidString
        }
    }
}

struct ReceiptWalletSummary: Identifiable, Equatable {
    let scope: ReceiptWalletScope
    let title: String
    let color: ReceiptWalletColor
    let receiptCount: Int

    var id: String { scope.id }
    var symbol: String? { scope == .favorites ? "star.fill" : nil }
    var countLabel: String { receiptCount == 1 ? "1 receipt" : "\(receiptCount) receipts" }
}

struct ReceiptWalletCollection: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
    var color: ReceiptWalletColor
    var receipts: Set<UUID>

    static func title(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func key(_ title: String) -> String {
        Self.title(title).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

enum ReceiptWalletCollectionError: LocalizedError {
    case missingTitle, duplicateTitle, walletUnavailable

    var errorDescription: String? {
        switch self {
        case .missingTitle: "Enter a wallet name."
        case .duplicateTitle: "A wallet already uses that name."
        case .walletUnavailable: "This wallet is no longer available."
        }
    }
}

enum ReceiptWalletCollectionChange: Sendable {
    case create(id: UUID, title: String, color: ReceiptWalletColor, receipts: Set<UUID>)
    case edit(id: UUID, title: String, color: ReceiptWalletColor)
    case delete(id: UUID)
    case assign(receipts: Set<UUID>, changes: [UUID: Bool])

    var referencedReceipts: Set<UUID> {
        switch self {
        case .create(_, _, _, let ids), .assign(let ids, _): ids
        default: []
        }
    }

    func apply(to wallets: inout [ReceiptWalletCollection]) throws {
        func validTitle(_ text: String, excluding id: UUID) throws -> String {
            let title = ReceiptWalletCollection.title(text)
            guard !title.isEmpty else { throw ReceiptWalletCollectionError.missingTitle }
            let key = ReceiptWalletCollection.key(title)
            guard !["all receipts", "favorites"].contains(key),
                  !wallets.contains(where: { $0.id != id && ReceiptWalletCollection.key($0.title) == key }) else {
                throw ReceiptWalletCollectionError.duplicateTitle
            }
            return title
        }

        switch self {
        case .create(let id, let text, let color, let receipts):
            guard !wallets.contains(where: { $0.id == id }) else { throw ReceiptStoreError.editConflict }
            let title = try validTitle(text, excluding: id)
            wallets.append(ReceiptWalletCollection(id: id, title: title, color: color, receipts: receipts))
        case .edit(let id, let text, let color):
            guard let index = wallets.firstIndex(where: { $0.id == id }) else { throw ReceiptWalletCollectionError.walletUnavailable }
            let title = try validTitle(text, excluding: id)
            wallets[index].title = title
            wallets[index].color = color
        case .delete(let id):
            wallets.removeAll { $0.id == id }
        case .assign(let ids, let changes):
            guard Set(changes.keys).isSubset(of: Set(wallets.map(\.id))) else { throw ReceiptWalletCollectionError.walletUnavailable }
            for index in wallets.indices {
                guard let include = changes[wallets[index].id] else { continue }
                if include { wallets[index].receipts.formUnion(ids) }
                else { wallets[index].receipts.subtract(ids) }
            }
        }
    }
}
