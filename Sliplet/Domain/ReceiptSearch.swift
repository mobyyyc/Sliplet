import Foundation

/// Memory-only index of decrypted records. Never serialized, logged or sent off device.
struct ReceiptSearchIndex: Sendable {
    enum Basis: String, Sendable { case merchant, corrected, sku, originalSKU, original, rawText, note }
    struct Match: Identifiable, Equatable, Sendable {
        let id: String
        let itemID: UUID?
        let title: String
        let basis: Basis
        let matchedText: String
        let sourceLineIDs: [UUID]
        let originalOnly: Bool
        var unparsed = false
    }
    struct Result: Identifiable {
        let record: ReceiptRecord
        let matches: [Match]
        var id: UUID { record.id }
    }
    private struct Term {
        let text: String
        let substring: Bool

        init(_ text: String) {
            self.text = text
            // Continuous CJK text can match inside a word. Decide once per query term.
            substring = text.unicodeScalars.contains {
                (0x3400...0x9FFF).contains($0.value) || (0x3040...0x30FF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value)
            }
        }
    }
    private struct Field: Sendable {
        let text: String
        let basis: Basis
        let tokens: [String]
        let literalTokens: [String]
        init(_ text: String?, _ basis: Basis) {
            self.text = text ?? ""; self.basis = basis
            let raw = ReceiptSearchText.tokens(self.text, expand: false)
            literalTokens = raw + (basis == .merchant ? [raw.joined()] : [])
            let expanded = raw.map { ReceiptSearchText.abbreviations[$0] ?? $0 }
            tokens = expanded + (basis == .merchant ? [raw.joined()] : [])
        }
        func contains(_ term: Term, literal: Bool = false) -> Bool {
            let words = literal ? literalTokens : tokens
            if basis == .merchant || term.substring { return words.contains { $0.contains(term.text) } }
            return words.contains { $0.hasPrefix(term.text) }
        }
    }
    private struct Item: Sendable {
        let id: UUID
        let currentID: UUID?
        let title: String
        let fields: [Field]
        let sourceIDs: [UUID]
        var unparsed = false
    }
    private struct Document: Sendable {
        let record: ReceiptRecord
        let merchants: [Field]
        let note: Field?
        let items: [Item]
    }
    private struct Query {
        let terms: [Term]
        let literalTerms: [Term]
        let searching: Bool

        init?(_ text: String) {
            guard text.count <= 512 else { return nil }
            literalTerms = ReceiptSearchText.tokens(text, expand: false).map(Term.init)
            terms = literalTerms.map { ReceiptSearchText.abbreviations[$0.text].map(Term.init) ?? $0 }
            searching = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if searching && terms.isEmpty { return nil }
        }

        func itemTerms(in document: Document) -> [Term] {
            terms.filter { term in !document.merchants.contains { $0.contains(term) } }
        }

        func matches(note: Field, merchants: [Field]) -> Bool {
            literalTerms.contains { note.contains($0, literal: true) } &&
                literalTerms.allSatisfy { term in
                    note.contains(term, literal: true) || merchants.contains { $0.contains(term, literal: true) }
                }
        }
    }
    private var documents: [Document] = []
    var count: Int { documents.count }
    // Reuse the index's stable newest-first sort, including the index prepared off-main.
    var orderedRecords: [ReceiptRecord] { documents.map(\.record) }

    #if DEBUG
    private(set) var lastRebuiltDocumentCount = 0
    #endif
    init(_ records: [ReceiptRecord] = []) { update(records) }

    /// Refresh record metadata while reusing normalized evidence for unchanged purchases.
    mutating func update(_ records: [ReceiptRecord]) {
        let previous = Dictionary(uniqueKeysWithValues: documents.map { ($0.record.id, $0) })
        #if DEBUG
        lastRebuiltDocumentCount = 0
        #endif
        documents = records.sorted(by: ReceiptHistory.newestFirst).map { record in
            if let cached = previous[record.id], cached.record.current.fields == record.current.fields,
               cached.record.original == record.original {
                let note = cached.record.note == record.note ? cached.note : record.note.map { Field($0, .note) }
                return Document(record: record, merchants: cached.merchants, note: note, items: cached.items)
            }
            #if DEBUG
            lastRebuiltDocumentCount += 1
            #endif
            return Self.document(record)
        }
    }
    private static func document(_ record: ReceiptRecord) -> Document {
        let source = Dictionary(uniqueKeysWithValues: record.original.rawOCR.map { ($0.id, $0.text) })
        var linkedOriginals = Set<UUID>()
        var items: [Item] = record.current.fields.items.map { current in
            let ids = Set(current.sourceLineIDs)
            let originals = record.original.fields.items.filter {
                $0.id == current.id || (!ids.isEmpty && !ids.isDisjoint(with: $0.sourceLineIDs))
            }
            linkedOriginals.formUnion(originals.map(\.id))
            let sourceIDs = Array(Set(current.sourceLineIDs + originals.flatMap(\.sourceLineIDs))).sorted { $0.uuidString < $1.uuidString }
            let fields = [Field(current.description, .corrected), Field(current.sku, .sku)]
                + originals.flatMap { [Field($0.description, .original), Field($0.sku, .originalSKU)] }
                + sourceIDs.compactMap { source[$0].map { Field($0, .rawText) } }
            return Item(id: current.id, currentID: current.id, title: current.description ?? "Description missing", fields: fields, sourceIDs: sourceIDs)
        }
        // Removed extraction lines remain evidence, never current purchases or current amounts.
        items += record.original.fields.items.filter { !linkedOriginals.contains($0.id) }.map { original in
            Item(id: original.id, currentID: nil, title: original.description ?? "Original description missing",
                 fields: [Field(original.description, .original), Field(original.sku, .originalSKU)]
                    + original.sourceLineIDs.compactMap { source[$0].map { Field($0, .rawText) } },
                 sourceIDs: original.sourceLineIDs)
        }
        let linkedRows = Set(items.flatMap(\.sourceIDs))
        items += record.original.rawOCR.filter { !linkedRows.contains($0.id) }.map { row in
            Item(id: row.id, currentID: nil, title: row.text, fields: [Field(row.text, .rawText)], sourceIDs: [row.id], unparsed: true)
        }
        return Document(record: record,
                        merchants: [Field(record.current.fields.merchant, .merchant), Field(record.original.fields.merchant, .merchant)],
                        note: record.note.map { Field($0, .note) }, items: items)
    }

    func results(query: String, collection: String = "All receipts", includeArchived: Bool = false,
                 merchant: ReceiptHistoryChoice = .all, month: ReceiptHistoryChoice = .all,
                 accepting: (ReceiptRecord) -> Bool = { _ in true }) -> [Result] {
        guard let query = Query(query) else { return [] }
        return documents.compactMap { document in
            let record = document.record
            guard Self.accepts(record, collection: collection, includeArchived: includeArchived,
                               merchant: merchant, month: month), accepting(record) else { return nil }
            if !query.searching { return Result(record: record, matches: []) }
            let remaining = query.itemTerms(in: document)
            if remaining.isEmpty {
                let field = document.merchants.first { field in query.terms.allSatisfy { field.contains($0) } } ?? document.merchants[0]
                return Result(record: record, matches: [.init(id: record.id.uuidString + "-merchant", itemID: nil,
                    title: record.current.fields.merchant ?? "Merchant missing", basis: .merchant, matchedText: field.text, sourceLineIDs: [], originalOnly: false)])
            }
            let hits: [Match] = document.items.compactMap { item in
                guard remaining.allSatisfy({ term in item.fields.contains { $0.contains(term) } }) else { return nil }
                let literalField = item.fields.first { field in
                    query.literalTerms.contains { term in !document.merchants.contains { $0.contains(term, literal: true) }
                        && field.contains(term, literal: true) }
                }
                let field = literalField ?? item.fields.first { field in
                    remaining.contains { field.contains($0) }
                } ?? item.fields[0]
                return Match(id: record.id.uuidString + item.id.uuidString, itemID: item.currentID, title: item.title,
                             basis: field.basis, matchedText: field.text, sourceLineIDs: item.sourceIDs, originalOnly: item.currentID == nil, unparsed: item.unparsed)
            }
            if !hits.isEmpty { return Result(record: record, matches: hits) }
            guard let note = document.note, query.matches(note: note, merchants: document.merchants) else { return nil }
            return Result(record: record, matches: [.init(id: record.id.uuidString + "-note", itemID: nil,
                title: "Receipt note", basis: .note, matchedText: note.text, sourceLineIDs: [], originalOnly: false)])
        }
    }

    func hasArchivedMatch(query: String, collection: String, merchant: ReceiptHistoryChoice,
                          month: ReceiptHistoryChoice, accepting: (ReceiptRecord) -> Bool) -> Bool {
        hasMatchingDocument(query) { record in
            record.isArchived && Self.accepts(record, collection: collection, includeArchived: true,
                                              merchant: merchant, month: month) && accepting(record)
        }
    }

    func hasMatchIgnoringPurchaseFilters(query: String, collection: String, includeArchived: Bool) -> Bool {
        hasMatchingDocument(query) {
            Self.accepts($0, collection: collection, includeArchived: includeArchived, merchant: .all, month: .all)
        }
    }

    /// Reuse the indexed evidence and stop at the first eligible match.
    private func hasMatchingDocument(_ query: String, accepting: (ReceiptRecord) -> Bool) -> Bool {
        guard let query = Query(query), query.searching else { return false }
        return documents.contains { document in
            guard accepting(document.record) else { return false }
            let remaining = query.itemTerms(in: document)
            return remaining.isEmpty || document.items.contains { item in
                remaining.allSatisfy { term in item.fields.contains { $0.contains(term) } }
            }
                || document.note.map { query.matches(note: $0, merchants: document.merchants) } == true
        }
    }

    private static func accepts(_ record: ReceiptRecord, collection: String, includeArchived: Bool,
                                merchant: ReceiptHistoryChoice, month: ReceiptHistoryChoice) -> Bool {
        (collection == "Archive" ? record.isArchived : includeArchived || !record.isArchived)
            && (collection != "Starred" || record.isStarred)
            && (collection != "Needs review" || !ReceiptCompletion.isComplete(record))
            && merchant.accepts(record.current.fields.merchant)
            && (month == .all || month.accepts(ReceiptHistory.monthKey(record)))
    }
}

enum ReceiptSearchText {
    // Finite, inspectable aliases. No rewrite of stored content, transliteration or model inference.
    static let abbreviations = ["mlk": "milk", "brd": "bread", "chkn": "chicken", "chk": "chicken", "org": "organic",
                                "og": "organic", "yog": "yogurt", "yoghurt": "yogurt", "strawb": "strawberry",
                                "strawberries": "strawberry", "tom": "tomato", "tomatoes": "tomato",
                                "pot": "potato", "potatoes": "potato", "grn": "green", "veg": "vegetable"]
    static func tokens(_ text: String, expand: Bool = true) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        return folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.map { expand ? abbreviations[$0] ?? $0 : $0 }
    }

}

enum ReceiptHistoryChoice: Hashable, Codable, Sendable { case all, missing, value(String)
    func accepts(_ value: String?) -> Bool {
        switch self { case .all: true; case .missing: value == nil; case .value(let expected): value == expected }
    }
}

enum ReceiptHistory {
    static func monthKey(_ record: ReceiptRecord) -> String? {
        record.current.fields.purchaseDate.map { String(format: "%04d-%02d", $0.year, $0.month) }
    }
    static func newestFirst(_ a: ReceiptRecord, _ b: ReceiptRecord) -> Bool {
        if let x = a.current.fields.purchaseDate, let y = b.current.fields.purchaseDate {
            if x.year != y.year { return x.year > y.year }
            if x.month != y.month { return x.month > y.month }
            if x.day != y.day { return x.day > y.day }
        } else if (a.current.fields.purchaseDate == nil) != (b.current.fields.purchaseDate == nil) {
            return a.current.fields.purchaseDate != nil // Missing civil dates stay after known dates.
        }
        if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
        return a.id.uuidString < b.id.uuidString
    }
    static func monthTitle(_ key: String?) -> String {
        guard let key else { return "Date missing" }
        let components = key.split(separator: "-").compactMap { Int($0) }
        guard components.count == 2 else { return key }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = calendar.date(from: DateComponents(year: components[0], month: components[1], day: 1, hour: 12)) else { return key }
        let format = DateFormatter(); format.calendar = calendar; format.timeZone = calendar.timeZone
        format.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return format.string(from: date)
    }
}
