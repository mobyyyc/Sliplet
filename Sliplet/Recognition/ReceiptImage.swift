import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct ReceiptImage: Sendable {
    let bytes: Data
    let mediaType: String
    let orientation: CGImagePropertyOrientation
    let pixelWidth: Int
    let pixelHeight: Int

    var pdfBytes: Data? = nil
    var originalBytes: Data { pdfBytes ?? bytes }

    static let maximumBytes = 32 * 1024 * 1024

    static func validateForHandoff(_ bytes: Data) throws {
        let metadata = try imageMetadata(bytes)
        guard CGImageSourceGetStatusAtIndex(metadata.source, 0) == .statusComplete else {
            throw ImportFailure.unsupportedImage
        }
    }

    static func decode(_ bytes: Data) throws -> ReceiptImage {
        let metadata = try imageMetadata(bytes)
        guard CGImageSourceCreateImageAtIndex(metadata.source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) != nil else {
            throw ImportFailure.unsupportedImage
        }
        return ReceiptImage(bytes: bytes, mediaType: metadata.mime, orientation: metadata.orientation,
                            pixelWidth: metadata.width, pixelHeight: metadata.height)
    }

    private static func imageMetadata(_ bytes: Data) throws -> (
        source: CGImageSource, mime: String, orientation: CGImagePropertyOrientation, width: Int, height: Int
    ) {
        guard !bytes.isEmpty, bytes.count <= maximumBytes else { throw ImportFailure.tooLarge }
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil), CGImageSourceGetCount(source) == 1,
              let identifier = CGImageSourceGetType(source) as String?,
              let type = UTType(identifier), let mime = type.preferredMIMEType,
              ["image/png", "image/jpeg", "image/heic", "image/heif"].contains(mime),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0,
              width <= 60_000, height <= 60_000, Int64(width) * Int64(height) <= 120_000_000 else {
            throw ImportFailure.unsupportedImage
        }
        let orientation = CGImagePropertyOrientation(rawValue: (properties[kCGImagePropertyOrientation] as? UInt32) ?? 1) ?? .up
        return (source, mime, orientation, width, height)
    }
}

enum ImportFailure: Error, Sendable {
    case tooLarge, unsupportedImage, unsupportedPDF, unavailableFile, noText, recognitionFailed
    var message: String {
        switch self {
        case .tooLarge: "Choose a receipt file under 32 MB."
        case .unsupportedImage: "This image could not be decoded. Choose a single PNG, JPEG or HEIC image."
        case .unsupportedPDF: "Choose an unprotected PDF with one page."
        case .unavailableFile: "Couldn’t open this receipt file. Try choosing it again."
        case .noText: "No readable text was found. You can retry or enter the receipt manually while viewing the original."
        case .recognitionFailed: "Text recognition stopped. You can retry or enter the receipt manually while viewing the original."
        }
    }
}


/// Shared validation and rendering for the app and its share extension.
enum ReceiptPDFSource {
    static let mediaType = "application/pdf"

    static func hasHeader(_ bytes: Data) -> Bool {
        bytes.starts(with: "%PDF-".utf8)
    }

    static func page(in bytes: Data) throws -> CGPDFPage {
        guard bytes.count <= ReceiptImage.maximumBytes else { throw ImportFailure.tooLarge }
        guard hasHeader(bytes), let provider = CGDataProvider(data: bytes as CFData),
              let document = CGPDFDocument(provider), !document.isEncrypted,
              document.numberOfPages == 1, let page = document.page(at: 1) else {
            throw ImportFailure.unsupportedPDF
        }
        let bounds = page.getBoxRect(.cropBox)
        guard [bounds.minX, bounds.minY, bounds.width, bounds.height].allSatisfy(\.isFinite),
              bounds.width >= 1, bounds.height >= 1,
              max(bounds.width, bounds.height) / min(bounds.width, bounds.height) <= 32 else {
            throw ImportFailure.unsupportedPDF
        }
        return page
    }

    static func raster(_ page: CGPDFPage, maximumSide: CGFloat, maximumScale: CGFloat = 2.5) throws -> CGImage {
        let bounds = page.getBoxRect(.cropBox)
        let rotated = page.rotationAngle % 180 != 0
        let size = rotated ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        let scale = min(maximumScale, maximumSide / max(size.width, size.height))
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
        context.concatenate(page.getDrawingTransform(.cropBox, rect: viewport, rotate: 0, preserveAspectRatio: true))
        context.clip(to: bounds)
        context.drawPDFPage(page)
        guard let image = context.makeImage() else { throw ImportFailure.unsupportedPDF }
        return image
    }
}
