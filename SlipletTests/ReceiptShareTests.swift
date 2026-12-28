import PDFKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Sliplet

@MainActor final class ReceiptShareTests: XCTestCase {
    func testOriginalAndMaskedOutput() throws {
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)
        for bytes in [try SyntheticFixture.imageData(), ReceiptPDFFixture.make(scanned: false)] {
            let source = try ReceiptImage.decodeOriginal(bytes)
            let raster = try XCTUnwrap(ReceiptDisplayImage.raster(source.bytes))
            let direct = try ReceiptProof.make(image: raster, format: .original, source: source, covers: [])
            XCTAssertEqual(direct.bytes, bytes)
            let masked = try ReceiptProof.make(image: raster, format: .original, source: source, covers: [full])
            XCTAssertNotEqual(masked.bytes, bytes)
            XCTAssertEqual(source.originalBytes, bytes)
            if masked.type == .pdf {
                let pdf = try XCTUnwrap(PDFDocument(data: masked.bytes))
                XCTAssertTrue(pdf.string?.isEmpty ?? true)
            } else {
                let covered = try XCTUnwrap(ReceiptDisplayImage.raster(masked.bytes))
                let gray = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                                                 space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
                gray.draw(covered, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                XCTAssertEqual(gray.data?.load(as: UInt8.self), 0)
            }
            XCTAssertThrowsError(try ReceiptProof.flatten(raster, covers: [.zero]))
        }
    }

    func testExportUsesOpaqueRGBPNGAndScalesLongReceipts() throws {
        XCTAssertNotNil(ReceiptShareRenderer.appIcon)
        let short = try ReceiptShareRenderer.render(SplitFixture.record(amounts: [499, 699]))
        let long = try ReceiptShareRenderer.render(SplitFixture.record(amounts: Array(repeating: 499, count: 500)))
        let proof = try ReceiptProof.make(image: long, format: .pdf, source: nil, covers: [])
        XCTAssertGreaterThan(try XCTUnwrap(PDFDocument(data: proof.bytes)).pageCount, 1)
        XCTAssertEqual(short.width, 1380)
        XCTAssertGreaterThan(long.height, short.height)
        XCTAssertGreaterThanOrEqual(long.width, 460)
        XCTAssertLessThanOrEqual(long.height, 32_000)
        let sample = XCTAttachment(data: try ReceiptShareRenderer.pngData(short), uniformTypeIdentifier: UTType.png.identifier)
        sample.name = "Sliplet receipt image"
        sample.lifetime = .keepAlways
        add(sample)
        for image in [short, long] {
            let bytes = try ReceiptShareRenderer.pngData(image)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData, nil))
            XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.png.identifier)
            XCTAssertEqual(CGImageSourceGetCount(source), 1)
            let decoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(decoded.width, image.width)
            XCTAssertEqual(decoded.height, image.height)
            XCTAssertEqual(decoded.colorSpace?.model, .rgb)
            XCTAssertTrue([CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(decoded.alphaInfo))
        }
    }
}
