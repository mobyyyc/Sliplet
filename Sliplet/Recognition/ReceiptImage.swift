import Foundation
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
        case .tooLarge: "Choose an image under 32 MB. Very large images cannot be stored."
        case .unsupportedImage: "This image could not be decoded. Choose a single PNG, JPEG or HEIC image."
        case .unsupportedPDF: "Choose an unprotected PDF with one page."
        case .unavailableFile: "The image could not be accessed. It may be unavailable or access may have been denied. Try Files or another photo."
        case .noText: "No readable text was found. You can retry or enter the receipt manually while viewing the original."
        case .recognitionFailed: "Text recognition stopped. You can retry or enter the receipt manually while viewing the original."
        }
    }
}
