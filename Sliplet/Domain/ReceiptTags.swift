import Foundation

enum ReceiptTags {
    static let maximumPerReceipt = 8
    static let maximumNameLength = 32
    private static let identityLocale = Locale(identifier: "en_US_POSIX")

    static func name(_ raw: String) -> String {
        raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .widthInsensitive], locale: identityLocale)
            .precomposedStringWithCanonicalMapping
    }

    static func validName(_ name: String) -> Bool {
        name.utf8.count <= 256 && !name.isEmpty && name.count <= maximumNameLength &&
            name == self.name(name) && !name.unicodeScalars.contains { $0.properties.generalCategory == .control }
    }

    static func uniqueNames<S: Sequence>(_ names: S) -> [String] where S.Element == String {
        var seen = Set<String>()
        return names.filter { seen.insert(key($0)).inserted }
    }

    static func validate(_ names: [String]) -> Bool {
        names.count <= maximumPerReceipt && names.allSatisfy(validName) && uniqueNames(names).count == names.count
    }
}

enum ReceiptBulkTagError: LocalizedError, Equatable {
    case receiptAtLimit

    var errorDescription: String? {
        "These tags would put a selected receipt over the \(ReceiptTags.maximumPerReceipt)-tag limit. Choose fewer tags or receipts."
    }
}
