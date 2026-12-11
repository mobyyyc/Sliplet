import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// PDF intake keeps the supplied file and uses an in-memory raster for image-based tools.
enum ReceiptPDF {
    static let mediaType = "application/pdf"

    static func hasHeader(_ bytes: Data) -> Bool {
        bytes.starts(with: "%PDF-".utf8)
    }

    private static func page(in bytes: Data) throws -> PDFPage {
        guard bytes.count <= ReceiptImage.maximumBytes else { throw ImportFailure.tooLarge }
        guard hasHeader(bytes), let document = PDFDocument(data: bytes), !document.isEncrypted,
              document.pageCount == 1, let page = document.page(at: 0), page.pageRef != nil else {
            throw ImportFailure.unsupportedPDF
        }
        return page
    }

    static func decode(_ bytes: Data) throws -> ReceiptImage {
        let page = try page(in: bytes)
        guard let source = page.pageRef else { throw ImportFailure.unsupportedPDF }
        let bounds = source.getBoxRect(.cropBox)
        guard [bounds.minX, bounds.minY, bounds.width, bounds.height].allSatisfy(\.isFinite),
              bounds.width >= 1, bounds.height >= 1,
              max(bounds.width, bounds.height) / min(bounds.width, bounds.height) <= 32 else {
            throw ImportFailure.unsupportedPDF
        }
        let rotated = source.rotationAngle % 180 != 0
        let size = rotated ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        let scale = min(2.5, 2600 / max(size.width, size.height))
        let width = Int(ceil(size.width * scale)), height = Int(ceil(size.height * scale))
        let viewport = CGRect(x: 0, y: 0, width: width, height: height)
        try Task.checkCancellation()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw ImportFailure.unsupportedPDF
        }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(viewport)
        context.concatenate(source.getDrawingTransform(.cropBox, rect: viewport, rotate: 0, preserveAspectRatio: true))
        context.clip(to: bounds)
        context.drawPDFPage(source)
        guard let preview = context.makeImage() else { throw ImportFailure.unsupportedPDF }
        let raster = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(raster, UTType.png.identifier as CFString, 1, nil) else {
            throw ImportFailure.unsupportedPDF
        }
        CGImageDestinationAddImage(destination, preview, nil)
        guard CGImageDestinationFinalize(destination) else { throw ImportFailure.unsupportedPDF }
        return ReceiptImage(bytes: raster as Data, mediaType: mediaType, orientation: .up,
                            pixelWidth: width, pixelHeight: height, pdfBytes: bytes)
    }

    static func text(in image: ReceiptImage) throws -> OCRResult? {
        guard let bytes = image.pdfBytes else { return nil }
        let page = try page(in: bytes)
        guard let source = page.pageRef else { throw ImportFailure.unsupportedPDF }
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
        try ReceiptPDF.hasHeader(bytes) ? ReceiptPDF.decode(bytes) : decode(bytes)
    }
}
