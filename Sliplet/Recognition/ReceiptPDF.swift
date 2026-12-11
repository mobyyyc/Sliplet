import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// PDF intake keeps the supplied file and uses an in-memory raster for image-based tools.
enum ReceiptPDF {
    static func decode(_ bytes: Data) throws -> ReceiptImage {
        let page = try ReceiptPDFSource.page(in: bytes)
        let preview = try ReceiptPDFSource.raster(page, maximumSide: 2600)
        let raster = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(raster, UTType.png.identifier as CFString, 1, nil) else {
            throw ImportFailure.unsupportedPDF
        }
        CGImageDestinationAddImage(destination, preview, nil)
        guard CGImageDestinationFinalize(destination) else { throw ImportFailure.unsupportedPDF }
        return ReceiptImage(bytes: raster as Data, mediaType: ReceiptPDFSource.mediaType, orientation: .up,
                            pixelWidth: preview.width, pixelHeight: preview.height, pdfBytes: bytes)
    }

    /// Prefer a complete text layer. A sparse or inconsistent layer gets a
    /// second read of the visible page, with evidence kept from one source.
    static func read(_ image: ReceiptImage, recognize: () throws -> OCRResult) throws -> ReceiptExtraction {
        let embedded = try text(in: image).map {
            try ReceiptParser.extraction($0, recognizer: "PDFKit embedded text")
        }
        let first = try embedded.map(assessment)
        if first?.canFinalize == true, let embedded { return embedded }

        try Task.checkCancellation()
        let scanned: ReceiptExtraction
        do {
            scanned = try ReceiptParser.extraction(recognize())
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if let embedded { return embedded }
            throw error
        }
        guard let embedded, let first else { return scanned }
        return try assessment(scanned).rank > first.rank ? scanned : embedded
    }

    private static func assessment(_ extraction: ReceiptExtraction) throws -> (
        canFinalize: Bool, rank: (Int, Int, Int, Int, Int)
    ) {
        let parsed = try JSONDecoder().decode(ParsedReceipt.self, from: extraction.rawParserOutput)
        let draft = ReceiptReviewDraft(parsed: parsed, useDefaultCurrency: true)
        let money = draft.reconciliation
        let itemCount = draft.fields.items.count
        let reconciled = itemCount > 0 && money.difference == 0 && (parsed.subtotal == nil || money.subtotalNote != nil)
        let totals = [parsed.total, parsed.subtotal].compactMap { $0 }.count
        let metadata = [parsed.merchant != nil, parsed.date != nil, parsed.currency != nil].filter { $0 }.count
        return (draft.canFinalize, (reconciled ? 1 : 0, parsed.total == nil ? 0 : 1, itemCount > 0 ? 1 : 0,
                                    totals + metadata, itemCount))
    }

    static func text(in image: ReceiptImage) throws -> OCRResult? {
        guard let bytes = image.pdfBytes else { return nil }
        guard let document = PDFDocument(data: bytes), let page = document.page(at: 0),
              let source = page.pageRef else { return nil }
        let viewport = CGRect(x: 0, y: 0, width: image.pixelWidth, height: image.pixelHeight)
        let transform = source.getDrawingTransform(.cropBox, rect: viewport, rotate: 0, preserveAspectRatio: true)
        let bounds = source.getBoxRect(.cropBox)
        guard let selection = page.selection(for: bounds) else { return nil }
        let lines = selection.selectionsByLine().prefix(10_000).compactMap { line -> ReceiptOCRLine? in
            guard let text = line.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            let rect = line.bounds(for: page).applying(transform).intersection(viewport)
            guard !rect.isNull, !rect.isEmpty else { return nil }
            let box = try? ReceiptOCRBox(x: rect.minX / viewport.width, y: rect.minY / viewport.height,
                                        width: rect.width / viewport.width, height: rect.height / viewport.height)
            return ReceiptOCRLine(id: UUID(), text: text, engineConfidence: nil, boundingBox: box)
        }
        return lines.isEmpty ? nil : OCRResult(lines: lines, revision: 1)
    }
}

extension ReceiptImage {
    static func decodeOriginal(_ bytes: Data) throws -> ReceiptImage {
        try ReceiptPDFSource.hasHeader(bytes) ? ReceiptPDF.decode(bytes) : decode(bytes)
    }
}
