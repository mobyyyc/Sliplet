import Foundation

/// No binary floating-point financial values. A currency specifies its minor-unit scale.
struct ReceiptCurrency: Codable, Equatable, Sendable {
    let code: String
    let minorUnitScale: UInt8
    static let cad = try! ReceiptCurrency(code: "CAD", minorUnitScale: 2)

    init(code: String, minorUnitScale: UInt8) throws {
        guard code.utf8.count == 3, code.utf8.allSatisfy({ (65...90).contains($0) }), minorUnitScale <= 6 else {
            throw ReceiptValidationError.invalidCurrency
        }
        self.code = code
        self.minorUnitScale = minorUnitScale
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(code: c.decode(String.self, forKey: .code),
                      minorUnitScale: c.decode(UInt8.self, forKey: .minorUnitScale))
    }
}

struct ReceiptMoney: Codable, Equatable, Sendable {
    let minorUnits: Int64
    let currency: ReceiptCurrency

    func adding(_ other: ReceiptMoney) throws -> ReceiptMoney {
        guard currency == other.currency else { throw ReceiptValidationError.currencyMismatch }
        let (result, overflow) = minorUnits.addingReportingOverflow(other.minorUnits)
        guard !overflow else { throw ReceiptValidationError.arithmeticOverflow }
        return ReceiptMoney(minorUnits: result, currency: currency)
    }

    func subtracting(_ other: ReceiptMoney) throws -> ReceiptMoney {
        guard currency == other.currency else { throw ReceiptValidationError.currencyMismatch }
        let (result, overflow) = minorUnits.subtractingReportingOverflow(other.minorUnits)
        guard !overflow else { throw ReceiptValidationError.arithmeticOverflow }
        return ReceiptMoney(minorUnits: result, currency: currency)
    }
}

/// coefficient / 10^scale; retains printed precision for quantities and rates.
/// Arithmetic/rounding policy belongs to the split engine. Do not convert this to Double.
struct ReceiptDecimal: Codable, Equatable, Sendable {
    let coefficient: Int64
    let scale: UInt8

    init(coefficient: Int64, scale: UInt8) throws {
        guard scale <= 9 else { throw ReceiptValidationError.invalidDecimal }
        self.coefficient = coefficient
        self.scale = scale
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(coefficient: c.decode(Int64.self, forKey: .coefficient),
                      scale: c.decode(UInt8.self, forKey: .scale))
    }
}

enum ReceiptValidationError: Error, Equatable {
    case invalidCurrency, invalidDecimal, currencyMismatch, arithmeticOverflow
    case invalidDate, duplicateIdentifier, invalidQuantity, invalidTimestamp, invalidEvidence
}

/// A printed civil date, with no invented time zone or purchase time.
struct ReceiptDate: Codable, Equatable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = DateComponents(year: year, month: month, day: day)
        guard (1...9999).contains(year), let date = calendar.date(from: components),
              calendar.dateComponents([.year, .month, .day], from: date) == components else {
            throw ReceiptValidationError.invalidDate
        }
        self.year = year; self.month = month; self.day = day
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(year: c.decode(Int.self, forKey: .year), month: c.decode(Int.self, forKey: .month),
                      day: c.decode(Int.self, forKey: .day))
    }
}

struct ReceiptLine: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    var description: String?
    var sku: String?
    var quantity: ReceiptDecimal?
    var unitPrice: ReceiptMoney?
    var amount: ReceiptMoney?
    var taxMarker: String?
    /// Display only. Keep the exact printed description for source checks and search.
    var paperName: String {
        guard let description = description?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty else { return "Description missing" }
        let price = unitPrice.map { ExactInput.format($0.minorUnits, scale: $0.currency.minorUnitScale) }
        let name = Self.removingUnitPrice(from: description, matching: price)
        guard let code = sku?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty else { return name }
        let escapedCode = NSRegularExpression.escapedPattern(for: code)
        let pattern = #"^(?:SKU\s*[:#]?\s*)?"# + escapedCode + #"\s+(?=\S)"#
        guard let prefix = name.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return name }
        return String(name[prefix.upperBound...])
    }

    /// Strip a trailing price annotation only when its number matches the recorded unit price.
    static func removingUnitPrice(from name: String, matching price: String?) -> String {
        let locale = Locale(identifier: "en_US_POSIX")
        guard let price, let expected = Decimal(string: price, locale: locale) else { return name }
        let number = #"([0-9]+(?:\.[0-9]+)?)"#
        let unit = #"(?:[ \t]*/[ \t]*[A-Za-z]+)?"#
        let annotated = #"(?i)\s+(?:(?:unit[ \t]+price|price[ \t]+per[ \t]+unit)[ \t]*[:=]?|(?:[0-9]+(?:\.[0-9]+)?[ \t]*(?:kg|g|lb|oz|l|ml|ea|each)?[ \t]*)?@)[ \t]*\$?"# + number + unit
        let perUnit = #"\s+\$?"# + number + #"[ \t]*/[ \t]*[A-Za-z]+"#
        let pattern = "(?:" + annotated + "|" + perUnit + #")[ \t]*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let suffix = Range(match.range, in: name),
              let numberRange = Range(match.range(at: 1), in: name) ?? Range(match.range(at: 2), in: name),
              Decimal(string: String(name[numberRange]), locale: locale) == expected,
              let cleaned = String(name[..<suffix.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty else { return name }
        return cleaned
    }

    var paperPriceUnit: String {
        guard let unit = unit?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty else { return "each" }
        switch unit.lowercased() {
        case "ea", "each", "pc", "pcs": return "each"
        default: return unit
        }
    }

    /// OCR line identities; optional because source linkage may be unavailable.
    var sourceLineIDs: [UUID]
    /// Literal printed measurement unit; never inferred from the item description.
    var unit: String? = nil
}

enum ReceiptDiscountScope: Codable, Hashable, Sendable {
    case subtotal
    case item(UUID)
}

struct ReceiptAdjustment: Codable, Equatable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable { case discount, tax, deposit, tip, other }
    let id: UUID
    var kind: Kind
    var label: String?
    var amount: ReceiptMoney?
    var rate: ReceiptDecimal?
    var sourceLineIDs: [UUID]
    /// Optional for receipts saved before discount placement was tracked.
    var discountScope: ReceiptDiscountScope? = nil
}

/// Optional values preserve unknowns. Even a matching total does not establish source verification.
struct ReceiptFields: Codable, Equatable, Sendable {
    var merchant: String?
    var purchaseDate: ReceiptDate?
    var currency: ReceiptCurrency?
    var items: [ReceiptLine]
    var adjustments: [ReceiptAdjustment]
    var subtotal: ReceiptMoney?
    var total: ReceiptMoney?

    func validate() throws {
        let ids = items.map(\.id) + adjustments.map(\.id)
        guard Set(ids).count == ids.count else { throw ReceiptValidationError.duplicateIdentifier }
        guard items.allSatisfy({ $0.quantity.map { $0.coefficient > 0 } ?? true }) else {
            throw ReceiptValidationError.invalidQuantity
        }
        let money = items.flatMap { [$0.unitPrice, $0.amount].compactMap { $0 } }
            + adjustments.compactMap(\.amount) + [subtotal, total].compactMap { $0 }
        guard money.allSatisfy({ $0.currency == currency }) else { throw ReceiptValidationError.currencyMismatch }
    }
}

/// Resolves explicit printed references within one receipt. A repeated code does not identify a row.
struct ReceiptDiscountReferences {
    private let isCostco: Bool
    private let itemsByCode: [String: [UUID]]

    init(merchant: String?, items: [ReceiptLine]) {
        let costco = merchant?.range(of: #"(?i)^\s*COSTCO\b"#, options: .regularExpression) != nil
        isCostco = costco
        var codes: [String: [UUID]] = [:]
        for item in items {
            let printed = item.sku ?? item.description.flatMap { description in
                if costco, let code = Self.referenceCode(in: description, pattern: #"^(?:[AEHN]\s+)?([0-9]{4,14})\s+(?=\p{L})"#) {
                    return code
                }
                return ReceiptParser.printedSKU(description)
            }
            if let code = printed.flatMap({ Self.normalizedCode($0, costco: costco) }) {
                codes[code, default: []].append(item.id)
            }
        }
        itemsByCode = codes
    }

    func itemID(for label: String?) -> UUID? {
        guard let label else { return nil }
        let code = (isCostco ? Self.costcoItemCode(in: label) : nil)
            ?? Self.referenceCode(in: label, pattern: #"(?i)\b(?:item|sku|product)(?:\s+code)?(?:\s*[:#]\s*|\s+)([A-Z0-9-]{4,24})\b"#)
        guard let code = code.flatMap({ Self.normalizedCode($0, costco: isCostco) }),
              let ids = itemsByCode[code], ids.count == 1 else { return nil }
        return ids.first
    }

    static func costcoItemCode(in label: String) -> String? {
        referenceCode(in: label, pattern: #"^\s*[0-9]{4,14}\s*/\s*([0-9]{4,14})\s*$"#)
    }

    private static func referenceCode(in text: String, pattern: String) -> String? {
        let matches = ReceiptParser.matches(pattern, text)
        guard matches.count == 1, let match = matches.first,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func normalizedCode(_ value: String, costco: Bool) -> String? {
        let code = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.range(of: #"^[A-Z0-9-]{4,24}$"#, options: .regularExpression) != nil else { return nil }
        if costco, code.utf8.allSatisfy({ (48...57).contains($0) }) {
            return String(code.drop(while: { $0 == "0" })).nilIfEmpty
        }
        return code
    }
}

/// Image-normalized Vision geometry; this is spatial data, never financial arithmetic.
struct ReceiptOCRBox: Codable, Equatable, Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    init(x: Double, y: Double, width: Double, height: Double) throws {
        guard [x, y, width, height].allSatisfy(\.isFinite), x >= 0, y >= 0,
              width > 0, height > 0, x + width <= 1, y + height <= 1 else {
            throw ReceiptValidationError.invalidEvidence
        }
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(x: c.decode(Double.self, forKey: .x), y: c.decode(Double.self, forKey: .y),
                      width: c.decode(Double.self, forKey: .width), height: c.decode(Double.self, forKey: .height))
    }
}

struct ReceiptOCRLine: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let text: String
    /// Optional original engine confidence; never a calibrated receipt correctness score.
    let engineConfidence: Float?
    /// Vision's normalized lower-left origin; nil when the recognizer did not supply geometry.
    let boundingBox: ReceiptOCRBox?

    init(id: UUID, text: String, engineConfidence: Float?, boundingBox: ReceiptOCRBox? = nil) {
        self.id = id; self.text = text; self.engineConfidence = engineConfidence; self.boundingBox = boundingBox
    }
}

struct ReceiptExtractionIssue: Codable, Equatable, Sendable {
    let code: String
    let sourceLineIDs: [UUID]
    let detail: String?
}

/// Stored reads use the original oriented coordinate space. Import crop/rotation
/// geometry is mapped back before storage. The unselected read remains evidence only.
struct ReceiptReadingPass: Codable, Equatable, Sendable {
    let lines: [ReceiptOCRLine]
    let revision: Int
    let usesLanguageCorrection: Bool
    func validate() throws {
        guard revision > 0, lines.count <= 2_000, lines.reduce(0, { $0 + $1.text.utf8.count }) <= 512 * 1_024,
              Set(lines.map(\.id)).count == lines.count,
              lines.allSatisfy({ $0.text.utf8.count <= 8_192 && ($0.engineConfidence.map { $0.isFinite && (0...1).contains($0) } ?? true) }) else {
            throw ReceiptValidationError.invalidEvidence
        }
    }
}
struct ReceiptReadingEvidence: Codable, Equatable, Sendable {
    enum Outcome: String, Codable, Sendable {
        case notNeeded, budgetExceeded, failed, timedOut, baselineRetained, correctionSelected
    }
    let baseline: ReceiptReadingPass
    let corrected: ReceiptReadingPass?
    let outcome: Outcome
    var selected: ReceiptReadingPass { outcome == .correctionSelected ? corrected ?? baseline : baseline }
    func validate(selectedLines: [ReceiptOCRLine]) throws {
        try baseline.validate(); try corrected?.validate()
        let hasCandidate = outcome == .baselineRetained || outcome == .correctionSelected
        guard !baseline.usesLanguageCorrection,
              corrected.map({ $0.usesLanguageCorrection }) ?? true,
              hasCandidate == (corrected != nil), selected.lines == selectedLines,
              corrected.map({ Set($0.lines.map(\.id)).isDisjoint(with: Set(baseline.lines.map(\.id))) }) ?? true else {
            throw ReceiptValidationError.invalidEvidence
        }
    }
}

struct ReceiptExtraction: Codable, Equatable, Sendable {
    let capturedAt: Date
    let recognizer: String
    let recognizerVersion: String
    let parser: String
    let parserVersion: String
    let rawOCR: [ReceiptOCRLine]
    /// Exact parser bytes including incomplete/uncertain fields; no lossy reserialization.
    let rawParserOutput: Data
    let fields: ReceiptFields
    let issues: [ReceiptExtractionIssue]
    /// Optional for records created before adaptive reading. Always encrypted with the record.
    var readingEvidence: ReceiptReadingEvidence? = nil

    func validate() throws {
        try fields.validate()
        try readingEvidence?.validate(selectedLines: rawOCR)
        guard capturedAt.timeIntervalSince1970.isFinite,
              Set(rawOCR.map(\.id)).count == rawOCR.count,
              rawOCR.allSatisfy({ $0.engineConfidence.map { $0.isFinite && (0...1).contains($0) } ?? true }) else {
            throw ReceiptValidationError.invalidEvidence
        }
        let sourceIDs = Set(rawOCR.map(\.id))
        let references = fields.items.flatMap(\.sourceLineIDs) + fields.adjustments.flatMap(\.sourceLineIDs)
            + issues.flatMap(\.sourceLineIDs)
        guard references.allSatisfy(sourceIDs.contains) else { throw ReceiptValidationError.invalidEvidence }
    }
}

struct ReceiptRevision: Codable, Equatable, Sendable, Identifiable {
    enum Review: String, Codable, Sendable {
        case draft, sourceReviewed, finished

        var isFinished: Bool { self != .draft }
    }
    let id: UUID
    let createdAt: Date
    let fields: ReceiptFields
    /// Historical source reviews and explicit finishes are distinct persisted decisions.
    let review: Review
    /// Optional exact editable input, including amounts whose currency is not yet known.
    /// Older encrypted documents decode this missing optional field as nil.
    var reviewInput: Data? = nil
}

struct ReceiptAsset: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let mediaType: String
    let byteCount: Int
    let sha256: Data
}

struct ReceiptRecord: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let createdAt: Date
    let updatedAt: Date
    let original: ReceiptExtraction
    let asset: ReceiptAsset
    let revisions: [ReceiptRevision]
    /// Optional for compatibility with encrypted documents written before wallet actions existed.
    var organization: ReceiptOrganization? = nil
    /// Versioned optional data inside the authenticated encrypted document; legacy records decode nil.
    var splitPlan: ReceiptSplitPlan? = nil
    var purchaseLinks: PurchaseLinks? = nil
    var refundLink: ReceiptRefundLink? = nil
    /// The user verified a refund whose printed total uses a positive sign.
    var positiveRefundConfirmed: Bool? = nil
    var isArchived: Bool { organization?.archived ?? false }
    var isStarred: Bool { organization?.starred ?? false }
    var note: String? { organization?.note }
    var tags: [String] { organization?.tags ?? [] }
    var current: ReceiptRevision { revisions.last! }

    func validate() throws {
        try original.validate()
        try splitPlan?.validateStructure()
        try validateItemCare()
        try purchaseLinks?.validate(owner: self)
        if let refundLink {
            guard refundLink.purchaseID != id, refundLink.purchaseAssetID != asset.id else {
                throw ReceiptValidationError.invalidEvidence
            }
        }
        guard ReceiptTags.validate(tags) else { throw ReceiptValidationError.invalidEvidence }
        if let note, !ReceiptOrganization.isValidNote(note) || ReceiptOrganization.normalizedNote(note) != note {
            throw ReceiptValidationError.invalidEvidence
        }
        guard !revisions.isEmpty, Set(revisions.map(\.id)).count == revisions.count else {
            throw ReceiptValidationError.duplicateIdentifier
        }
        guard createdAt.timeIntervalSince1970.isFinite, updatedAt.timeIntervalSince1970.isFinite,
              revisions.allSatisfy({ $0.createdAt.timeIntervalSince1970.isFinite }),
              revisions.first!.createdAt == createdAt, revisions.last!.createdAt == updatedAt,
              updatedAt >= createdAt else { throw ReceiptValidationError.invalidTimestamp }
        let sourceIDs = Set(original.rawOCR.map(\.id))
        var previous = createdAt
        for revision in revisions {
            try revision.fields.validate()
            if revision.review == .finished && revision.reviewInput == nil {
                throw ReceiptValidationError.invalidEvidence
            }
            if let input = revision.reviewInput {
                guard input.count <= 2 * 1024 * 1024 else { throw ReceiptValidationError.invalidEvidence }
                let draft = try JSONDecoder().decode(ReceiptReviewDraft.self, from: input)
                try draft.validateAssistedReadings(assetSHA256: asset.sha256)
                if revision.review == .finished {
                    guard draft.fields == revision.fields, draft.canFinalize else {
                        throw ReceiptValidationError.invalidEvidence
                    }
                }
            }
            let references = revision.fields.items.flatMap(\.sourceLineIDs) + revision.fields.adjustments.flatMap(\.sourceLineIDs)
            guard references.allSatisfy(sourceIDs.contains) else { throw ReceiptValidationError.invalidEvidence }
            guard revision.createdAt >= previous else { throw ReceiptValidationError.invalidTimestamp }
            previous = revision.createdAt
        }
        guard revisions.first!.fields == original.fields, revisions.first!.review == .draft,
              asset.byteCount > 0, asset.sha256.count == 32 else { throw ReceiptValidationError.invalidEvidence }
    }
}

struct ReceiptOrganization: Codable, Equatable, Sendable {
    var archived = false
    var starred = false
    var note: String? = nil
    var tags: [String]? = nil
    var itemCare: [ReceiptItemCare]? = nil

    static let noteCharacterLimit = 500

    static func normalizedNote(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func isValidNote(_ text: String) -> Bool {
        text.utf8.count <= 4_000 && text.count <= noteCharacterLimit
    }
}

enum ReceiptWalletAction: String, Codable, CaseIterable, Sendable, Identifiable {
    case archive, star, delete, none
    var id: String { rawValue }
    var title: String {
        switch self { case .archive: "Archive"; case .star: "Star"; case .delete: "Delete"; case .none: "None" }
    }
    var symbol: String {
        switch self { case .archive: "archivebox"; case .star: "star"; case .delete: "trash"; case .none: "minus" }
    }
    func title(for record: ReceiptRecord) -> String {
        if self == .archive && record.isArchived { return "Unarchive" }
        if self == .star && record.isStarred { return "Unstar" }
        return title
    }
}

enum ReceiptPaperAppearance: String, Codable, CaseIterable, Sendable, Identifiable {
    case matchAppearance, alwaysWhite, warmWhite, charcoal

    var id: String { rawValue }
    var title: String {
        switch self {
        case .matchAppearance: "Automatic"
        case .alwaysWhite: "White"
        case .warmWhite: "Cream"
        case .charcoal: "Charcoal"
        }
    }
}

enum ReceiptWalletColor: String, Codable, CaseIterable, Sendable, Identifiable {
    case brown, ivory, black

    var id: String { rawValue }
    var title: String {
        switch self {
        case .brown: "Brown"
        case .ivory: "Ivory"
        case .black: "Black"
        }
    }
}

struct ReceiptWalletSettings: Codable, Equatable, Sendable {
    var leftSwipe: ReceiptWalletAction
    var rightSwipe: ReceiptWalletAction
    var paperAppearance: ReceiptPaperAppearance
    var walletColor: ReceiptWalletColor
    // Keep paperAppearance as the fallback for wallets created before per-wallet styling.
    var allPaper: ReceiptPaperAppearance?
    var favoritesPaper: ReceiptPaperAppearance?
    var favoritesColor: ReceiptWalletColor?

    init(leftSwipe: ReceiptWalletAction = .archive, rightSwipe: ReceiptWalletAction = .star,
         paperAppearance: ReceiptPaperAppearance = .matchAppearance, walletColor: ReceiptWalletColor = .brown) {
        self.leftSwipe = leftSwipe
        self.rightSwipe = rightSwipe
        self.paperAppearance = paperAppearance
        self.walletColor = walletColor
    }

    private enum CodingKeys: String, CodingKey { case leftSwipe, rightSwipe, paperAppearance, walletColor, allPaper, favoritesPaper, favoritesColor }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        leftSwipe = try values.decode(ReceiptWalletAction.self, forKey: .leftSwipe)
        rightSwipe = try values.decode(ReceiptWalletAction.self, forKey: .rightSwipe)
        paperAppearance = try values.decodeIfPresent(ReceiptPaperAppearance.self, forKey: .paperAppearance) ?? .matchAppearance
        walletColor = try values.decodeIfPresent(ReceiptWalletColor.self, forKey: .walletColor) ?? .brown
        allPaper = try values.decodeIfPresent(ReceiptPaperAppearance.self, forKey: .allPaper)
        favoritesPaper = try values.decodeIfPresent(ReceiptPaperAppearance.self, forKey: .favoritesPaper)
        favoritesColor = try values.decodeIfPresent(ReceiptWalletColor.self, forKey: .favoritesColor)
    }
}
