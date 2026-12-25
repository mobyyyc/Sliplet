#if DEBUG && targetEnvironment(simulator)
import CryptoKit
import XCTest
@testable import Sliplet

/// Frozen Vision input to the parser. No raster, corrected fields or predictions.
struct FrozenReceiptSource: Codable {
    let imageDigest: Data
    let pass: ReceiptReadingPass
    let projection: ReceiptPhotoPreprocessor.Projection?
    let adjustment: ReceiptPhotoAdjustment

    func restore(for digest: Data) throws -> ReceiptSourceSnapshot {
        guard imageDigest == digest else { throw ReceiptValidationError.invalidEvidence }
        return try ReceiptSourceSnapshot(pass, adjustment: adjustment, undoDeskew: projection?.originalBox)
    }
}

extension ReceiptSourceSnapshot {
    /// Ignore fresh parser UUIDs only. Preserve discount targets via the same ordered ID mapping.
    static func canonical(_ input: ParsedReceipt) throws -> ParsedReceipt {
        var parsed = input
        var ids = [UUID: UUID]()
        for (i, line) in input.lines.enumerated() {
            guard ids[line.id] == nil, let id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", i + 1)) else {
                throw ReceiptValidationError.invalidEvidence
            }
            ids[line.id] = id
            parsed.lines[i].id = id
        }
        for (i, line) in input.lines.enumerated() {
            if case .item(let original) = line.discountScope {
                guard let target = ids[original] else { throw ReceiptValidationError.invalidEvidence }
                parsed.lines[i].discountScope = .item(target)
            }
        }
        return parsed
    }

    /// Compare ordered graph and exact draft content per image. Only aggregate counts leave staging.
    func fingerprint(rows: [Row], parsed: ParsedReceipt) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var hash = SHA256()
        func append<T: Encodable>(_ value: T) throws {
            hash.update(data: try encoder.encode(value))
            hash.update(data: Data([10]))
        }
        try append(pass)
        try append(pass.lines.map { originalBoxes[$0.id] })
        for row in rows {
            try append(row.source.ids)
            try append(row.spans)
            try append(row.prices().map(\.id))
        }
        let stable = try Self.canonical(parsed)
        try append(stable)
        try append(ReceiptReviewDraft(parsed: stable, useDefaultCurrency: true).fields)
        return Data(hash.finalize())
    }
}

final class FrozenReceiptSourceTests: XCTestCase {
    func testRestorePreservesOriginalAndRejectsMismatchedImage() throws {
        let box = try ReceiptOCRBox(x: 0.25, y: 0.5, width: 0.25, height: 0.1)
        let line = ReceiptOCRLine(id: UUID(), text: "茶🍵 3.45", engineConfidence: 0.84, boundingBox: box)
        let pass = ReceiptReadingPass(lines: [line], revision: 3, usesLanguageCorrection: false)
        let adjustment = ReceiptPhotoAdjustment(turns: 1, crop: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        let rect = CGRect(x: 0, y: 0, width: 120, height: 250)
        let projection = ReceiptPhotoPreprocessor.Projection(source: rect, canvas: rect, angle: 0.03)
        let source = FrozenReceiptSource(imageDigest: Data([1]), pass: pass, projection: projection, adjustment: adjustment)
        let copy = try JSONDecoder().decode(FrozenReceiptSource.self, from: JSONEncoder().encode(source))
        XCTAssertThrowsError(try copy.restore(for: Data([2])))
        let restored = try copy.restore(for: Data([1]))
        XCTAssertEqual(restored.pass, pass)
        XCTAssertEqual(restored.originalBoxes[line.id], try adjustment.originalBox(projection.originalBox(box)))
        XCTAssertEqual(try restored.linkedRows().first?.prices().first?.minorUnits, 345)
    }

    func testDiscountOwnershipChangesFingerprintEvenForEqualPurchases() throws {
        let lines = ["TEA 3.45", "TEA 3.45"].map { ReceiptOCRLine(id: UUID(), text: $0, engineConfidence: nil) }
        let snapshot = try ReceiptSourceSnapshot(.init(lines: lines, revision: 3, usesLanguageCorrection: false))
        let rows = try snapshot.linkedRows()
        func signature(_ index: Int) throws -> Data {
            var parsed = ParsedReceipt()
            parsed.lines = lines.map { .init(kind: "purchase", description: "TEA", amount: 345, sourceLineIDs: [$0.id]) }
            let target = parsed.lines[index].id
            parsed.lines.append(.init(kind: "discount", description: "SAVE", amount: -5,
                                      sourceLineIDs: [], discountScope: .item(target)))
            return try snapshot.fingerprint(rows: rows, parsed: parsed)
        }
        XCTAssertEqual(try signature(0), try signature(0))
        XCTAssertNotEqual(try signature(0), try signature(1))
    }
}
#endif
