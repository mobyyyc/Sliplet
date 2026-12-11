import Foundation

/// A frozen export preview. Search can match several items in a receipt, but
/// each saved receipt contributes only once to this report.
struct ReceiptReimbursement: Sendable {
    struct Row: Identifiable, Sendable {
        let id: UUID
        let revisionID: UUID
        let asset: ReceiptAsset
        let merchant: String?
        let date: ReceiptDate?
        let currency: ReceiptCurrency?
        let total: ReceiptMoney?
        let reviewed: Bool

        init(_ record: ReceiptRecord) {
            id = record.id
            revisionID = record.current.id
            asset = record.asset
            let fields = record.current.fields
            merchant = fields.merchant
            date = fields.purchaseDate
            currency = fields.currency
            total = fields.total
            reviewed = ReceiptCompletion.isComplete(record)
        }

        func originalPath(number: Int) throws -> String {
            let fileExtension: String
            switch asset.mediaType {
            case "image/png": fileExtension = "png"
            case "image/jpeg": fileExtension = "jpg"
            case "image/heic": fileExtension = "heic"
            case "image/heif": fileExtension = "heif"
            case ReceiptPDFSource.mediaType: fileExtension = "pdf"
            default: throw ReceiptStoreError.invalidAsset
            }
            return "Receipts/" + String(format: "%04d", number) + "." + fileExtension
        }
    }

    struct CurrencyTotal: Identifiable, Sendable {
        let code: String
        let amount: Decimal
        let scale: Int
        var id: String { code }
        var formatted: String {
            amount.formatted(.currency(code: code).presentation(.isoCode).precision(.fractionLength(scale)))
        }
    }

    let tag: String?
    let rows: [Row]
    let totals: [CurrencyTotal]
    let needsReview: Int
    let missingTotal: Int

    init(tag: String, records: [ReceiptRecord]) {
        let tagKey = ReceiptTags.key(tag)
        self.init(records: records.filter { record in record.tags.contains { ReceiptTags.key($0) == tagKey } }, tag: tag)
    }

    init(selectedIDs: Set<UUID>, records: [ReceiptRecord]) {
        self.init(records: records.filter { selectedIDs.contains($0.id) }, tag: nil)
    }

    private init(records: [ReceiptRecord], tag: String?) {
        self.tag = tag
        var seen = Set<UUID>()
        let rows = records.filter { seen.insert($0.id).inserted }.map(Row.init)
        self.rows = rows
        let amounts = rows.compactMap(\.total)
        missingTotal = rows.count - amounts.count
        needsReview = rows.count(where: { !$0.reviewed })
        totals = Dictionary(grouping: amounts, by: { $0.currency.code }).map { code, amounts in
            let scale = amounts.map { Int($0.currency.minorUnitScale) }.max() ?? 0
            let sum = amounts.reduce(Decimal.zero) { result, money in
                result + Decimal(money.minorUnits) / pow(Decimal(10), Int(money.currency.minorUnitScale))
            }
            return CurrencyTotal(code: code, amount: sum, scale: scale)
        }.sorted { $0.code < $1.code }
    }

    func csv() throws -> Data {
        var lines = ["Purchase date,Merchant,Currency,Total,Status,Original receipt"]
        for (index, row) in rows.enumerated() {
            let total = row.total.map { ExactInput.format($0.minorUnits, scale: $0.currency.minorUnitScale) } ?? ""
            lines.append([
                ExactInput.dateText(row.date),
                Self.csvText(row.merchant ?? ""),
                row.total?.currency.code ?? row.currency?.code ?? "",
                total,
                row.reviewed ? "Reviewed" : "Needs review",
                try row.originalPath(number: index + 1)
            ].joined(separator: ","))
        }
        // A UTF-8 BOM keeps international merchant names readable in spreadsheet apps.
        return Data(("\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    private static func csvText(_ value: String) -> String {
        let first = value.drop(while: { $0.isWhitespace || $0 == "\u{FEFF}" }).first
        // Merchant text can come from an import. Quoting alone does not stop spreadsheet formulas.
        let unsafePrefix = first.map { "=+-@＝＋－＠".contains($0) } == true ||
            value.first.map { $0.isNewline || $0 == "\t" } == true
        let text = (unsafePrefix ? "'" : "") + value
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
