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
            let height = Double(page.height)
            let span = ceil(height * 0.6)
            let halves = try [height - span, 0].map { top -> [ReceiptOCRLine] in
                let rect = CGRect(x: 0, y: top, width: Double(page.width), height: span)
                guard let crop = page.cropping(to: rect) else { throw ReceiptValidationError.invalidEvidence }
                let region = try ReceiptOCRBox(x: 0, y: (height - top - span) / height, width: 1, height: span / height)
                return try recognize(crop).map { line in
                    guard let b = line.boundingBox else { throw ReceiptValidationError.invalidEvidence }
                    let mapped = try ReceiptRegionReadingJob.originalBox(
                        local: CGRect(x: b.x, y: b.y, width: b.width, height: b.height), region: region)
                    return ReceiptOCRLine(id: line.id, text: line.text, engineConfidence: line.engineConfidence, boundingBox: mapped)
                }
            }
            return stitch(bottom: halves[0], top: halves[1])
        }
    }

    static func stitch(bottom: [ReceiptOCRLine], top: [ReceiptOCRLine]) -> [ReceiptOCRLine] {
        // Prefer whitespace common to both crops. Never deduplicate by text or value.
        let boxes = (bottom + top).compactMap(\.boundingBox).filter { $0.y < 0.57 && $0.y + $0.height > 0.43 }
        func clearance(_ y: Double) -> Double {
            boxes.reduce(0.06 - abs(y - 0.5)) { min($0, max($1.y - y, y - $1.y - $1.height)) }
        }
        let seam = (440...560).map { Double($0) / 1000 }.max { clearance($0) < clearance($1) } ?? 0.5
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
