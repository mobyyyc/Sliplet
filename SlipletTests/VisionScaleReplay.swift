#if DEBUG && targetEnvironment(simulator)
import CoreImage
@testable import Sliplet

enum VisionScaleReplay {
    enum Mode: String, CaseIterable { case vision, contrast, reduced, tiles }

    static func read(_ image: ReceiptImage, page: CGImage, mode: Mode, context: CIContext) throws -> [ReceiptOCRLine] {
        func recognize(_ pixels: CGImage) throws -> [ReceiptOCRLine] {
            try ReceiptRecognitionJob().run(image, pixels: pixels).lines
        }
        switch mode {
        case .vision: return try recognize(page)
        case .contrast, .reduced:
            let input = CIImage(cgImage: page)
            let output: CIImage
            if mode == .reduced {
                let scale = min(1, 1800 / max(input.extent.width, input.extent.height))
                output = input.applyingFilter("CILanczosScaleTransform", parameters: [
                    kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1])
            } else {
                output = input.applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 0, kCIInputContrastKey: 1.25])
            }
            guard let rendered = context.createCGImage(output, from: output.extent.integral) else {
                throw ReceiptValidationError.invalidEvidence
            }
            return try recognize(rendered)
        case .tiles:
            return try tiled(image, page: page, count: 2).lines
        }
    }

    struct Mosaic {
        let lines: [ReceiptOCRLine]
        let seams: [Double]
    }

    static func tiled(_ image: ReceiptImage, page: CGImage, count: Int) throws -> Mosaic {
        guard [2, 4].contains(count), page.height >= count else { throw ReceiptValidationError.invalidEvidence }
        let height = Double(page.height)
        var result = [ReceiptOCRLine](), seams = [Double]()
        for i in 0..<count {
            try Task.checkCancellation()
            let low = max(0, floor(height * (Double(i) - 0.2) / Double(count)))
            let high = min(height, ceil(height * (Double(i) + 1.2) / Double(count)))
            let rect = CGRect(x: 0, y: height - high, width: Double(page.width), height: high - low)
            let region = try ReceiptOCRBox(x: 0, y: low / height, width: 1, height: (high - low) / height)
            let lines = try autoreleasepool { () throws -> [ReceiptOCRLine] in
                guard let crop = page.cropping(to: rect) else { throw ReceiptValidationError.invalidEvidence }
                return try ReceiptRecognitionJob().run(image, pixels: crop).lines.map { line in
                    guard let b = line.boundingBox else { throw ReceiptValidationError.invalidEvidence }
                    let mapped = try ReceiptRegionReadingJob.originalBox(
                        local: CGRect(x: b.x, y: b.y, width: b.width, height: b.height), region: region)
                    return ReceiptOCRLine(id: line.id, text: line.text, engineConfidence: line.engineConfidence, boundingBox: mapped)
                }
            }
            if i == 0 { result = lines; continue }
            let seam = boundary(result + lines, center: Double(i) / Double(count), radius: 0.12 / Double(count))
            seams.append(seam)
            result = stitch(bottom: result, top: lines, at: seam)
        }
        return Mosaic(lines: result, seams: seams)
    }

    static func boundary(_ lines: [ReceiptOCRLine], center: Double, radius: Double) -> Double {
        let boxes = lines.compactMap(\.boundingBox).filter { $0.y < center + radius * 1.2 && $0.y + $0.height > center - radius * 1.2 }
        func clearance(_ y: Double) -> Double {
            boxes.reduce(radius - abs(y - center)) { min($0, max($1.y - y, y - $1.y - $1.height)) }
        }
        return (-60...60).map { center + Double($0) * radius / 60 }.max { clearance($0) < clearance($1) } ?? center
    }

    static func stitch(bottom: [ReceiptOCRLine], top: [ReceiptOCRLine], at chosen: Double? = nil) -> [ReceiptOCRLine] {
        let seam = chosen ?? boundary(bottom + top, center: 0.5, radius: 0.06)
        func above(_ line: ReceiptOCRLine) -> Bool {
            guard let box = line.boundingBox else { return false }
            return box.y + box.height / 2 >= seam
        }
        return top.filter(above) + bottom.filter { !above($0) }
    }

    /// Estimate residual drift from separated fragments on several rows.
    /// Only the parser receives projected centers. Original observations stay intact.
    static func aligned(_ lines: [ReceiptOCRLine]) throws -> [ReceiptOCRLine] {
        guard lines.allSatisfy({ $0.boundingBox != nil }) else { return lines }
        var slopes = [Double]()
        for row in ReceiptParser.rows(lines) {
            guard let left = row.parts.first?.boundingBox, let right = row.parts.last?.boundingBox else { continue }
            let dx = right.x + right.width / 2 - left.x - left.width / 2
            guard dx > 0.25 else { continue }
            slopes.append((right.y + right.height / 2 - left.y - left.height / 2) / dx)
        }
        guard slopes.count >= 3 else { return lines }
        let slope = slopes.sorted()[slopes.count / 2]
        guard abs(slope) > 0.001, abs(slope) < 0.04,
              slopes.filter({ abs($0 - slope) < 0.004 }).count * 3 >= slopes.count * 2 else { return lines }
        return try lines.map { line in
            guard let b = line.boundingBox else { return line }
            let y = b.y - slope * (b.x + b.width / 2 - 0.5)
            guard y >= 0, y + b.height <= 1 else { return line }
            return ReceiptOCRLine(id: line.id, text: line.text, engineConfidence: line.engineConfidence,
                boundingBox: try ReceiptOCRBox(x: b.x, y: y, width: b.width, height: b.height))
        }
    }
}
#endif
