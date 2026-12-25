import CoreImage
import ImageIO
import Foundation

/// A transient Vision input. Geometry stays in corrected space until parsing is complete.
struct ReceiptPhotoPreprocessor {
    let pixels: CGImage
    let source: CGRect
    let canvas: CGRect
    let angle: CGFloat
    private static let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: NSNull()])

    static func prepare(_ image: ReceiptImage) throws -> Self? {
        guard image.pdfBytes == nil, image.pixelWidth * image.pixelHeight <= 20_000_000,
              let data = CGImageSourceCreateWithData(image.bytes as CFData, nil),
              let preview = CGImageSourceCreateThumbnailAtIndex(data, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 512
              ] as CFDictionary), let plan = try analyze(preview) else { return nil }
        try Task.checkCancellation()
        guard let cg = CGImageSourceCreateImageAtIndex(data, 0, nil) else { return nil }
        var input = CIImage(cgImage: cg).oriented(image.orientation)
        let source = input.extent
        let scale = min(source.width, source.height)
        if plan.shadows {
            // Divide by a smooth estimate of paper brightness, with a floor for dark backgrounds.
            let paper = input.clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: min(64, scale * 0.022)])
                .cropped(to: source)
                .applyingFilter("CIColorClamp", parameters: ["inputMinComponents": CIVector(x: 0.55, y: 0.55, z: 0.55, w: 0)])
            input = paper.applyingFilter("CIDivideBlendMode", parameters: [kCIInputBackgroundImageKey: input])
        }
        if plan.soft {
            input = input.clampedToExtent().applyingFilter("CIUnsharpMask", parameters: [
                kCIInputRadiusKey: min(2, scale * 0.0015), kCIInputIntensityKey: 0.48
            ]).cropped(to: source)
        }
        if plan.angle != 0 {
            input = input.transformed(by: CGAffineTransform(rotationAngle: plan.angle))
        }
        let canvas = input.extent.integral
        guard canvas.width * canvas.height <= 22_000_000 else { return nil }
        input = input.composited(over: CIImage(color: .white).cropped(to: canvas))
        guard let pixels = context.createCGImage(input, from: canvas) else { return nil }
        try Task.checkCancellation()
        return Self(pixels: pixels, source: source, canvas: canvas, angle: plan.angle)
    }

    struct Plan {
        let angle: CGFloat
        let shadows: Bool
        let soft: Bool
    }

    static func analyze(_ preview: CGImage) throws -> Plan? {
        let w = preview.width, h = preview.height
        guard min(w, h) >= 96, max(w, h) <= 512 else { return nil }
        var gray = [UInt8](repeating: 0, count: w * h)
        let drawn = gray.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
            context.draw(preview, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        var highlights = [UInt8](repeating: 0, count: 64)
        var edges = [(Int, Int)]()
        var strong = 0
        for y in 1..<(h - 1) {
            for x in (w / 10)..<(w - w / 10) {
                let index = y * w + x
                let tile = y * 8 / h * 8 + x * 8 / w
                highlights[tile] = max(highlights[tile], gray[index])
                let contrast = abs(Int(gray[index - w]) - Int(gray[index + w]))
                if contrast >= 32 {
                    edges.append((x - w / 2, y))
                    if contrast >= 100 { strong += 1 }
                }
            }
        }
        guard edges.count >= 200 else { return nil }
        let sorted = highlights.sorted()
        let shadows = sorted[52] >= 185 && sorted[12] >= 100 && sorted[52] - sorted[12] >= 36
        let soft = strong * 12 < edges.count
        // A deskewed receipt concentrates text edges into horizontal bands.
        // Sample a bounded set of points and require a clear gain over zero rotation.
        let sample = stride(from: 0, to: edges.count, by: max(1, edges.count / 3000)).map { edges[$0] }
        func score(_ degrees: Double) -> Int {
            let slope = tan(degrees * .pi / 180)
            var rows = [Int](repeating: 0, count: h + 128)
            for (x, y) in sample {
                rows[y + 64 - Int((Double(x) * slope).rounded())] += 1
            }
            return rows.reduce(0) { $0 + $1 * $1 }
        }
        let baseline = score(0)
        var best = baseline, degrees = 0.0
        for step in -20...20 where step != 0 {
            try Task.checkCancellation()
            let candidate = Double(step) / 2
            let value = score(candidate)
            if value > best { best = value; degrees = candidate }
        }
        let angle = best * 100 > baseline * 120 && abs(degrees) >= 1 ? degrees * .pi / 180 : 0
        guard angle != 0 || shadows || soft else { return nil }
        return Plan(angle: angle, shadows: shadows, soft: soft)
    }

    var projection: Projection { Projection(source: source, canvas: canvas, angle: angle) }

    func originalBox(_ box: ReceiptOCRBox) throws -> ReceiptOCRBox {
        try projection.originalBox(box)
    }

    /// Geometry only, so original coordinates can be recovered without retaining pixels.
    struct Projection: Codable, Sendable {
        let source: CGRect
        let canvas: CGRect
        let angle: CGFloat

        func originalBox(_ box: ReceiptOCRBox) throws -> ReceiptOCRBox {
            guard angle != 0 else { return box }
            let rect = CGRect(x: canvas.minX + box.x * canvas.width, y: canvas.minY + box.y * canvas.height,
                              width: box.width * canvas.width, height: box.height * canvas.height)
                .applying(CGAffineTransform(rotationAngle: -angle)).intersection(source)
            let x = (rect.minX - source.minX) / source.width
            let y = (rect.minY - source.minY) / source.height
            return try ReceiptOCRBox(x: x, y: y, width: min(1 - x, rect.width / source.width),
                                     height: min(1 - y, rect.height / source.height))
        }
    }
}
