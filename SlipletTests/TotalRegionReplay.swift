#if DEBUG && targetEnvironment(simulator)
import CoreImage
import ImageIO
@testable import Sliplet

/// Simulator experiment. Routing and selection have no access to corrected fields.
enum TotalRegionReplay {
    struct Band {
        let lower: Double
        let upper: Double
        let anchor: ReceiptParser.Row?
    }

    static func band(_ lines: [ReceiptOCRLine], parsed: ParsedReceipt) -> Band? {
        let rows = ReceiptParser.rows(lines)
        let labels = rows.filter { ReceiptParser.summaryLabel($0.text)?.kind == .total }
        guard labels.count <= 1 else { return nil }
        let payment = rows.first {
            ReceiptParser.first(#"^(?:VISA|MASTERCARD|DEBIT|CREDIT|INTERAC|AMEX|CARD|CASH|AMOUNT|TENDER)\b"#,
                                ReceiptParser.fieldText($0.text)) != nil && ReceiptParser.monetaryTokens($0.text).count == 1
        }
        if let total = parsed.total {
            guard let label = labels.first, let payment, payment.center < label.center,
                  let paid = ReceiptParser.firstPrintedMoney(payment.text), paid != total,
                  ReceiptParser.first(#"^CASH\b"#, ReceiptParser.fieldText(payment.text)) == nil else { return nil }
        }
        let subtotal = rows.last { ReceiptParser.summaryLabel($0.text)?.kind == .subtotal }
        guard let row = labels.first ?? subtotal ?? payment, row.height > 0 else { return nil }
        let h = min(0.26, max(0.09, row.height * (labels.isEmpty ? 12 : 6)))
        let middle = row.center + (labels.isEmpty ? (subtotal == nil ? 0.28 : -0.28) * h : 0)
        return Band(lower: max(0, middle - h/2), upper: min(1, middle + h/2), anchor: labels.first)
    }

    /// Independent wide control for pages with no legible summary heading.
    static func footer(_ lines: [ReceiptOCRLine], parsed: ParsedReceipt) -> Band? {
        guard parsed.total == nil else { return nil }
        let labels = ReceiptParser.rows(lines).filter { ReceiptParser.summaryLabel($0.text)?.kind == .total }
        guard labels.count <= 1 else { return nil }
        let upper = min(1, max(0.55, (labels.first?.center ?? 0) + 0.12))
        return Band(lower: upper - 0.55, upper: upper, anchor: labels.first)
    }

    static func read(_ image: ReceiptImage, transform: ReceiptPhotoPreprocessor?, band: Band,
                     contrast: Bool) throws -> [ReceiptOCRLine] {
        guard let src = CGImageSourceCreateWithData(image.bytes as CFData, nil),
              let raw = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw ReceiptValidationError.invalidEvidence }
        // Use the original pixels before the whole-page 4096 cap and any shadow correction.
        let oriented = CIImage(cgImage: raw).oriented(image.orientation)
        let canvas = transform?.canvas ?? oriented.extent
        let region = CGRect(x: canvas.minX, y: canvas.minY + canvas.height * band.lower,
                            width: canvas.width, height: canvas.height * (band.upper - band.lower)).integral.intersection(canvas)
        guard !region.isEmpty else { throw ReceiptValidationError.invalidEvidence }
        var crop = oriented.transformed(by: CGAffineTransform(rotationAngle: transform?.angle ?? 0))
            .composited(over: CIImage(color: .white)).cropped(to: region)
            .transformed(by: CGAffineTransform(translationX: -region.minX, y: -region.minY))
        if contrast {
            crop = crop.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.25])
        }
        let scale = min(2, 4096 / region.width, sqrt(8_000_000 / (region.width * region.height)))
        crop = crop.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1])
        let context = CIContext(options: [.cacheIntermediates: false])
        guard let pixels = context.createCGImage(crop, from: crop.extent.integral) else {
            throw ReceiptValidationError.invalidEvidence
        }
        let box = try ReceiptOCRBox(x: 0, y: (region.minY - canvas.minY) / canvas.height,
                                    width: 1, height: region.height / canvas.height)
        let result = try ReceiptRecognitionJob().run(image, pixels: pixels)
        return try result.lines.compactMap { line in
            guard let b = line.boundingBox else { return nil }
            let mapped = try ReceiptRegionReadingJob.originalBox(
                local: CGRect(x: b.x, y: b.y, width: b.width, height: b.height), region: box)
            return ReceiptOCRLine(id: line.id, text: line.text, engineConfidence: line.engineConfidence, boundingBox: mapped)
        }
    }

    struct Candidate {
        let amount: ReceiptMoney
        let evidence: [ReceiptOCRLine]
    }

    enum Rejection: String {
        case noLabel, competingLabels, noPrice, ambiguousSyntax, unresolved, currency, amount, displaced
    }

    static func candidate(_ lines: [ReceiptOCRLine], band: Band, currency: ReceiptCurrency?,
                          transform: ReceiptPhotoPreprocessor? = nil,
                          reject: (Rejection) -> Void = { _ in }) throws -> Candidate? {
        let parsed = ReceiptParser.parse(lines)
        let draft = ReceiptReviewDraft(parsed: parsed, useDefaultCurrency: true).fields
        let rows = ReceiptParser.rows(lines)
        let labels = rows.filter { ReceiptParser.summaryLabel($0.text)?.kind == .total }
        guard let row = labels.first else { reject(.noLabel); return nil }
        guard labels.count == 1 else { reject(.competingLabels); return nil }
        guard ReceiptParser.summaryAmountSyntaxIsClear(row.text) else {
            reject(ReceiptParser.monetaryTokens(row.text).isEmpty ? .noPrice : .ambiguousSyntax)
            return nil
        }
        guard let amount = draft.total else { reject(.unresolved); return nil }
        guard amount.currency == currency,
              !parsed.issues.contains(where: { $0.code == "currency_conflicting" }) else {
            reject(.currency); return nil
        }
        guard ReceiptParser.firstPrintedMoney(row.text) == amount.minorUnits else { reject(.amount); return nil }
        if let anchor = band.anchor, abs(anchor.center - row.center) > max(anchor.height, row.height) {
            reject(.displaced); return nil
        }
        let evidence = try row.parts.map { part -> ReceiptOCRLine in
            guard let b = part.boundingBox else { throw ReceiptValidationError.invalidEvidence }
            return ReceiptOCRLine(id: part.id, text: part.text, engineConfidence: part.engineConfidence,
                                  boundingBox: try transform?.originalBox(b) ?? b)
        }
        return Candidate(amount: amount, evidence: evidence)
    }
}
#endif
