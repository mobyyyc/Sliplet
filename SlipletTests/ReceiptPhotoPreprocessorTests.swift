import XCTest
import UIKit
@testable import Sliplet

@MainActor final class ReceiptPhotoPreprocessorTests: XCTestCase {
    private func fixture(angle: CGFloat = 0, shadow: Bool = false, soft: Bool = false) throws -> ReceiptImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let data = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 500), format: format).pngData { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 500))
            if shadow {
                UIColor(white: 0.65, alpha: 1).setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 500))
            }
            let cg = ctx.cgContext
            cg.translateBy(x: 200, y: 250)
            cg.rotate(by: angle * .pi / 180)
            UIColor(white: soft ? 0.76 : 0.1, alpha: 1).setFill()
            for row in 0..<15 {
                for column in 0..<14 {
                    ctx.fill(CGRect(x: column * 21 - 146, y: row * 26 - 180, width: 13, height: 8))
                }
            }
        }
        return try ReceiptImage.decode(data)
    }

    private func value(_ image: CGImage, _ x: Int, _ y: Int) throws -> Int {
        let crop = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
            bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(try XCTUnwrap(context.data).load(as: UInt8.self))
    }

    func testCleanAndPDFInputsBypassRendering() throws {
        XCTAssertNil(try ReceiptPhotoPreprocessor.prepare(fixture()))
        let pdf = try ReceiptImage.decodeOriginal(ReceiptPDFFixture.make(scanned: true))
        XCTAssertNil(try ReceiptPhotoPreprocessor.prepare(pdf))
    }

    func testBothSkewDirectionsPreserveSourceAndUndoRotation() throws {
        for degrees: CGFloat in [-6, 4] {
            let image = try fixture(angle: degrees)
            let original = image.bytes
            let result = try XCTUnwrap(ReceiptPhotoPreprocessor.prepare(image))
            XCTAssertEqual(result.angle * 180 / .pi, degrees, accuracy: 0.5)
            XCTAssertEqual(image.originalBytes, original)
            let point = CGPoint(x: 80, y: 300).applying(CGAffineTransform(rotationAngle: result.angle))
            let box = try ReceiptOCRBox(x: (point.x - result.canvas.minX) / result.canvas.width - 0.01,
                                        y: (point.y - result.canvas.minY) / result.canvas.height - 0.01,
                                        width: 0.02, height: 0.02)
            let mapped = try result.originalBox(box)
            XCTAssertEqual(mapped.x + mapped.width / 2, 0.2, accuracy: 0.001)
            XCTAssertEqual(mapped.y + mapped.height / 2, 0.6, accuracy: 0.001)
        }
    }

    func testRotatedReceiptThroughVisionAndReview() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let bytes = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 1000), format: format).pngData { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 1000))
            ctx.cgContext.translateBy(x: 400, y: 500)
            ctx.cgContext.rotate(by: 5 * .pi / 180)
            let rows = ["FICTIONAL SHOP", "2026-01-12"] + Array(repeating: "APPLE JUICE     2.50", count: 8)
                + ["SUBTOTAL       20.00", "TOTAL          20.00"]
            for (index, text) in rows.enumerated() {
                (text as NSString).draw(at: CGPoint(x: -290, y: -400 + 66 * index),
                    withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 40, weight: .regular),
                                     .foregroundColor: UIColor.black])
            }
        }
        let image = try ReceiptImage.decode(bytes)
        let plan = try XCTUnwrap(ReceiptPhotoPreprocessor.prepare(image))
        XCTAssertEqual(plan.angle * 180 / .pi, 5, accuracy: 1)
        let reader = VisionReceiptReader(adjustment: ReceiptPhotoAdjustment(), adaptive: false, job: ReceiptRecognitionJob())
        let reading = try await ReceiptRecognitionEngine.read(image, using: reader)
        let title = try XCTUnwrap(reading.extraction.rawOCR.first { $0.text.contains("FICTIONAL") }?.boundingBox)
        XCTAssertGreaterThan(title.y, 0.8)
        XCTAssertLessThan(title.x, 0.25)
        XCTAssertFalse(reading.draft.lines.isEmpty)
        XCTAssertEqual(image.originalBytes, bytes)
    }

    func testShadowCorrectionBrightensPaperWithoutErasingInk() throws {
        let result = try XCTUnwrap(ReceiptPhotoPreprocessor.prepare(fixture(shadow: true)))
        let paper = try value(result.pixels, 100, 35)
        XCTAssertGreaterThan(paper, 220)
        XCTAssertLessThan(try value(result.pixels, 60, 74), 90)
    }

    func testSoftEdgesGainContrast() throws {
        let result = try XCTUnwrap(ReceiptPhotoPreprocessor.prepare(fixture(soft: true)))
        XCTAssertLessThan(try value(result.pixels, 54, 70), 193)
    }
}
