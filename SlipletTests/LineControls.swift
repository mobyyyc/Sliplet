#if DEBUG && targetEnvironment(simulator)
import CoreImage
import XCTest
@testable import Sliplet

/// Label-conditioned probes. Results never enter ordinary recognition or the baseline score.
enum LineControls {
    static func normalized(_ value: String) -> String {
        value.uppercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func amounts(_ text: String) -> [Int64] {
        ReceiptParser.monetaryTokens(text).compactMap {
            guard let range = Range($0.range, in: text) else { return nil }
            return ReceiptParser.printedMoney(String(text[range]))
        }
    }

    static func hit(_ items: [ReceiptLine], _ target: ReceiptLine) -> Bool {
        items.contains { $0.amount == target.amount && normalized($0.paperName) == normalized(target.paperName) }
    }

    static func replay(_ lines: [ReceiptOCRLine], _ target: ReceiptLine) -> Bool {
        hit(ReceiptReviewDraft(parsed: ReceiptParser.parse(lines), useDefaultCurrency: true).fields.items, target)
    }

    static func aligned(_ name: String, _ price: String) throws -> [ReceiptOCRLine] {
        try [(name, 0.05, 0.62), (price, 0.75, 0.20)].map { text, x, width in
            ReceiptOCRLine(id: UUID(), text: text, engineConfidence: 1,
                boundingBox: try ReceiptOCRBox(x: x, y: 0.5, width: width, height: 0.04))
        }
    }

    struct Reference: Decodable {
        struct Part: Decodable { let text: String; let box: ReceiptOCRBox }
        let sha256: Data
        let parts: [Part]

        func inspect(_ image: ReceiptImage, original: CIImage, context: CIContext, expected: ReceiptFields,
                     actual: ReceiptFields, trace: inout RecognitionTrace) throws {
            guard parts.count >= 2, parts.allSatisfy({ !$0.text.isEmpty }),
                  let price = parts.last, let value = ReceiptParser.printedMoney(price.text) else {
                throw ReceiptValidationError.invalidEvidence
            }
            trace.count("manual.rows")
            let extent = original.extent
            let bounds = parts.reduce(CGRect.null) { union, part in
                let b = part.box
                return union.union(CGRect(x: extent.minX + b.x * extent.width, y: extent.minY + b.y * extent.height,
                                          width: b.width * extent.width, height: b.height * extent.height))
            }
            let rect = bounds.insetBy(dx: -bounds.height * 0.5, dy: -bounds.height * 0.1).integral.intersection(extent)
            guard let pixels = context.createCGImage(original, from: rect) else { throw ReceiptValidationError.invalidEvidence }
            let crop = try ReceiptRecognitionJob().run(image, pixels: pixels).lines
            let ordered = crop.sorted { ($0.boundingBox?.x ?? 0) < ($1.boundingBox?.x ?? 0) }
            let joined = ordered.map(\.text).joined(separator: " ")
            let printed = parts.dropLast().map(\.text).joined(separator: " ")
            if amounts(joined) == [value] { trace.count("manual.price") }
            if normalized(joined) == normalized(printed + " " + price.text) { trace.count("manual.literal") }
            let matches = expected.items.filter { normalized($0.description ?? "") == normalized(printed)
                && $0.amount?.minorUnits == value && $0.amount?.currency.minorUnitScale == 2 }
            guard matches.count == 1, let target = matches.first else { trace.count("manual.unaligned"); return }
            let oracle = parts.map { ReceiptOCRLine(id: UUID(), text: $0.text, engineConfidence: nil, boundingBox: $0.box) }
            if hit(actual.items, target) { trace.count("manual.baseline") }
            if replay(oracle, target) { trace.count("manual.transcript") }
            if replay(crop, target) { trace.count("manual.crop") }
            // Only exchange text and geometry for unambiguous one-to-one column matches.
            guard ordered.count == parts.count, zip(ordered, parts).allSatisfy({ line, part in
                guard let b = line.boundingBox else { return false }
                let x = (rect.minX + (b.x + b.width / 2) * rect.width - extent.minX) / extent.width
                return x >= part.box.x && x <= part.box.x + part.box.width
            }) else { trace.count("manual.swapSkipped"); return }
            trace.count("manual.swaps")
            func combine(_ text: [ReceiptOCRLine], _ layout: [ReceiptOCRLine]) -> [ReceiptOCRLine] {
                zip(text, layout).map { ReceiptOCRLine(id: $0.id, text: $0.text, engineConfidence: nil, boundingBox: $1.boundingBox) }
            }
            if replay(combine(oracle, ordered), target) { trace.count("manual.ocrBoxes") }
            if replay(combine(ordered, oracle), target) { trace.count("manual.ocrText") }
        }
    }

    static func inspect(_ image: ReceiptImage, prepared: ReceiptPhotoPreprocessor?, lines: [ReceiptOCRLine],
                        expected: ReceiptFields, actual: ReceiptFields, trace: inout RecognitionTrace,
                        references: [Reference], times: inout [Double]) throws {
        guard let source = CGImageSourceCreateWithData(image.bytes as CFData, nil),
              let raw = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ReceiptValidationError.invalidEvidence
        }
        let original = CIImage(cgImage: raw).oriented(image.orientation)
        let context = CIContext(options: [.cacheIntermediates: false])
        for reference in references {
            try reference.inspect(image, original: original, context: context, expected: expected, actual: actual, trace: &trace)
        }
        let anchors = Dictionary(grouping: lines.flatMap { line in amounts(line.text).map { ($0, line) } }, by: { $0.0 })
        let grouped = ReceiptParser.rows(lines)
        for item in expected.items {
            try Task.checkCancellation()
            guard let amount = item.amount, amount.currency.minorUnitScale == 2,
                  !normalized(item.description ?? "").isEmpty else { trace.count("anchor.unscorable"); continue }
            let value = amount.minorUnits
            let control = try aligned(item.paperName, ExactInput.format(value, scale: 2))
            trace.count(replay(control, item) ? "ideal.pass" : "ideal.fail")
            guard expected.items.filter({ $0.amount?.minorUnits == value }).count == 1 else {
                trace.count("anchor.repeatedReference"); continue
            }
            guard let matches = anchors[value] else { trace.count("anchor.absent"); continue }
            guard matches.count == 1 else { trace.count("anchor.ambiguous"); continue }
            let anchor = matches[0].1
            guard let box = anchor.boundingBox, let row = grouped.first(where: { $0.ids.contains(anchor.id) }) else {
                trace.count("anchor.unplaced"); continue
            }
            // Extend across the receipt before undoing deskew. CI uses Vision's lower-left origin.
            let bottom = max(0, box.y - box.height * 0.30)
            let band = try ReceiptOCRBox(x: 0, y: bottom, width: 1,
                height: min(1 - bottom, box.height * 1.60))
            let region = try prepared?.originalBox(band) ?? band
            let extent = original.extent
            let rect = CGRect(x: extent.minX + region.x * extent.width, y: extent.minY + region.y * extent.height,
                              width: region.width * extent.width, height: region.height * extent.height)
                .integral.intersection(extent)
            guard let pixels = context.createCGImage(original, from: rect) else {
                trace.count("anchor.unplaced"); continue
            }
            trace.count("anchor.located")
            let base = hit(actual.items, item)
            let prefix = base ? "kept." : "missed."
            let start = ProcessInfo.processInfo.systemUptime
            let crop = try autoreleasepool { try ReceiptRecognitionJob().run(image, pixels: pixels).lines }
            times.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            let rows = ReceiptParser.rows(crop)
            trace.count(prefix + "attempted")
            if rows.count != 1 { trace.count(prefix + (rows.isEmpty ? "empty" : "multiple")) }
            if rows.contains(where: { amounts($0.text).contains(value) }) { trace.count(prefix + "price") }
            if replay(row.parts, item) { trace.count(prefix + "isolated") }
            if replay(crop, item) {
                trace.count(prefix + "crop")
                if rows.count == 1 { trace.count(prefix + "single") }
            }
        }
    }
}

final class LineControlTests: XCTestCase {
    func testAlignment() throws {
        let item = ReceiptLine(id: UUID(), description: "TEA",
            amount: ReceiptMoney(minorUnits: 345, currency: .cad), sourceLineIDs: [])
        XCTAssertTrue(LineControls.replay(try LineControls.aligned("TEA", "3.45"), item))
        XCTAssertFalse(LineControls.replay(try LineControls.aligned("TEA", "3.46"), item))
        XCTAssertEqual(LineControls.amounts("3.45 3.45"), [345, 345])
    }
}
#endif
