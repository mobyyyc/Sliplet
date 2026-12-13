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
    var paperAppearance: ReceiptPaperAppearance = .matchAppearance

    var id: String { scope.id }
    var symbol: String? { scope == .favorites ? "star.fill" : nil }
    var countLabel: String { receiptCount == 1 ? "1 receipt" : "\(receiptCount) receipts" }
}

struct ReceiptWalletCollection: Codable, Identifiable, Hashable, Sendable {
    static let reservedTitleKeys: Set<String> = ["all receipts", "favorites"]

    let id: UUID
    var title: String
    var color: ReceiptWalletColor
    var receipts: Set<UUID>
    var rule: ReceiptWalletRule?
    var excludedReceipts: Set<UUID>?
    var paperAppearance: ReceiptPaperAppearance?

    func membership() -> (ReceiptRecord) -> Bool {
        let matches = rule?.predicate()
        let excluded = excludedReceipts ?? []
        return { record in
            if excluded.contains(record.id) { return false }
            return receipts.contains(record.id) || matches?(record) == true
        }
    }

    mutating func assign(_ ids: Set<UUID>, include: Bool) {
        var excluded = excludedReceipts ?? []
        if include {
            receipts.formUnion(ids)
            excluded.subtract(ids)
        } else {
            receipts.subtract(ids)
            excluded.formUnion(ids)
        }
        excludedReceipts = excluded.isEmpty ? nil : excluded
    }

    mutating func forgetReceipt(_ id: UUID) {
        receipts.remove(id)
        excludedReceipts?.remove(id)
        if excludedReceipts?.isEmpty == true { excludedReceipts = nil }
    }

    static func title(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func key(_ title: String) -> String {
        Self.title(title).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

enum ReceiptWalletCollectionError: LocalizedError {
    case missingTitle, duplicateTitle, walletUnavailable, invalidRule

    var errorDescription: String? {
        switch self {
        case .missingTitle: "Enter a wallet name."
        case .duplicateTitle: "A wallet already uses that name."
        case .walletUnavailable: "This wallet is no longer available."
        case .invalidRule: "Check the wallet’s automatic rules before saving."
        }
    }
}

enum ReceiptWalletCollectionChange: Sendable {
    case create(id: UUID, title: String, color: ReceiptWalletColor, receipts: Set<UUID>, rule: ReceiptWalletRule? = nil)
    case edit(id: UUID, title: String, color: ReceiptWalletColor, rule: ReceiptWalletRule? = nil)
    case customize(id: UUID, color: ReceiptWalletColor, paper: ReceiptPaperAppearance)
    case delete(id: UUID)
    case assign(receipts: Set<UUID>, changes: [UUID: Bool])

    var referencedReceipts: Set<UUID> {
        switch self {
        case .create(_, _, _, let ids, _), .assign(let ids, _): ids
        default: []
        }
    }

    func apply(to wallets: inout [ReceiptWalletCollection]) throws {
        func validTitle(_ text: String, excluding id: UUID) throws -> String {
            let title = ReceiptWalletCollection.title(text)
            guard !title.isEmpty else { throw ReceiptWalletCollectionError.missingTitle }
            let key = ReceiptWalletCollection.key(title)
            guard !ReceiptWalletCollection.reservedTitleKeys.contains(key),
                  !wallets.contains(where: { $0.id != id && ReceiptWalletCollection.key($0.title) == key }) else {
                throw ReceiptWalletCollectionError.duplicateTitle
            }
            return title
        }

        switch self {
        case .create(let id, let text, let color, let receipts, let rule):
            guard !wallets.contains(where: { $0.id == id }) else { throw ReceiptStoreError.editConflict }
            guard rule?.isValid != false else { throw ReceiptWalletCollectionError.invalidRule }
            let title = try validTitle(text, excluding: id)
            wallets.append(ReceiptWalletCollection(id: id, title: title, color: color, receipts: receipts, rule: rule))
        case .edit(let id, let text, let color, let rule):
            guard let index = wallets.firstIndex(where: { $0.id == id }) else { throw ReceiptWalletCollectionError.walletUnavailable }
            guard rule?.isValid != false else { throw ReceiptWalletCollectionError.invalidRule }
            let title = try validTitle(text, excluding: id)
            wallets[index].title = title
            wallets[index].color = color
            wallets[index].rule = rule
        case .customize(let id, let color, let paper):
            guard let index = wallets.firstIndex(where: { $0.id == id }) else { throw ReceiptWalletCollectionError.walletUnavailable }
            wallets[index].color = color
            wallets[index].paperAppearance = paper
        case .delete(let id):
            wallets.removeAll { $0.id == id }
        case .assign(let ids, let changes):
            guard Set(changes.keys).isSubset(of: Set(wallets.map(\.id))) else { throw ReceiptWalletCollectionError.walletUnavailable }
            for index in wallets.indices {
                guard let include = changes[wallets[index].id] else { continue }
                wallets[index].assign(ids, include: include)
            }
        }
    }
}
