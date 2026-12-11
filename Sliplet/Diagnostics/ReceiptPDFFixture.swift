#if DEBUG
import UIKit

@MainActor enum ReceiptPDFFixture {
    static let textName = "P29 Text Receipt.pdf"
    static let scanName = "P29 Scanned Receipt.pdf"
    static let textMerchant = "COSTCO"
    static let scanMerchant = "NO FRILLS"

    static func make(scanned: Bool, pages: Int = 1) -> Data {
        let size = CGSize(width: 340, height: 280)
        let bounds = CGRect(origin: .zero, size: size)
        let merchant = scanned ? scanMerchant : textMerchant
        let lines = [merchant, "2026-10-07", "APPLES 4.25", "BREAD 3.50",
                     "SUBTOTAL 7.75", "TOTAL 7.75", "CAD"]
        func drawReceipt(in context: CGContext) {
            context.setFillColor(UIColor.white.cgColor)
            context.fill(bounds)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 18, weight: .medium), .foregroundColor: UIColor.black
            ]
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 24, y: 20 + index * 32), withAttributes: attributes)
            }
        }
        let scan: UIImage?
        if scanned {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            format.opaque = true
            scan = UIGraphicsImageRenderer(size: size, format: format).image { drawReceipt(in: $0.cgContext) }
        } else {
            scan = nil
        }
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { renderer in
            for _ in 0..<pages {
                renderer.beginPage()
                if let scan { scan.draw(in: bounds) }
                else { drawReceipt(in: renderer.cgContext) }
            }
        }
    }

    static func seedFilesIfRequested() {
        #if targetEnvironment(simulator)
        guard SyntheticNativePreview.enabled, ProcessInfo.processInfo.arguments.contains("--p2901-pdf-fixtures") else { return }
        let documents = URL.documentsDirectory
        try? make(scanned: false).write(to: documents.appendingPathComponent(textName), options: .atomic)
        try? make(scanned: true).write(to: documents.appendingPathComponent(scanName), options: .atomic)
        #endif
    }
}
#endif
