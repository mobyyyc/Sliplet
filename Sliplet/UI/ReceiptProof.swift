import SwiftUI
import PDFKit
import UniformTypeIdentifiers

/// The editor and final encoder use the same upright pixels. Never draw covers
/// over a PDF page: the original content would still be extractable.
enum ReceiptProof {
    enum Format: String, CaseIterable {
        case digital = "Digital receipt"
        case pdf = "Receipt PDF"
        case original = "Original"
    }

    static func flatten(_ image: CGImage, covers: [CGRect]) throws -> CGImage {
        guard !covers.isEmpty else { return image }
        guard covers.count <= 100,
              let context = CGContext(data: nil, width: image.width, height: image.height,
                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw ImportFailure.unsupportedImage }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.draw(image, in: bounds)
        context.setFillColor(gray: 0, alpha: 1)
        for rect in covers {
            guard [rect.minX, rect.minY, rect.width, rect.height].allSatisfy(\.isFinite),
                  rect.width > 0, rect.height > 0, rect.minX >= -0.00001, rect.minY >= -0.00001,
                  rect.maxX <= 1.00001, rect.maxY <= 1.00001 else { throw ImportFailure.unsupportedImage }
            context.fill(CGRect(x: rect.minX * bounds.width, y: (1 - rect.maxY) * bounds.height,
                                width: rect.width * bounds.width, height: rect.height * bounds.height).integral)
        }
        guard let result = context.makeImage() else { throw ImportFailure.unsupportedImage }
        return result
    }

    static func make(image: CGImage, format: Format, source: ReceiptImage?, covers: [CGRect]) throws -> ReceiptShareImage {
        try Task.checkCancellation()
        if format == .original && source == nil { throw ImportFailure.unavailableFile }
        if format == .original, let source, covers.isEmpty {
            let type: UTType
            if source.pdfBytes != nil { type = .pdf }
            else {
                guard let mime = UTType(mimeType: source.mediaType),
                      [.jpeg, .png, .heic, .heif].contains(mime) else { throw ImportFailure.unsupportedImage }
                type = mime
            }
            return ReceiptShareImage(bytes: source.originalBytes, type: type)
        }
        let pixels = try flatten(image, covers: covers)
        if format == .pdf || (format == .original && source?.pdfBytes != nil) {
            let data = NSMutableData()
            guard let consumer = CGDataConsumer(data: data) else { throw ImportFailure.unsupportedPDF }
            let document = try ProofPDF(consumer)
            try document.append(pixels)
            document.close()
            return ReceiptShareImage(bytes: data as Data, type: .pdf)
        }
        return ReceiptShareImage(bytes: try ReceiptShareRenderer.pngData(pixels))
    }
}

/// Letter pages, 36 pt margins. Cut between printed rows when a clear gap
/// exists. Photo-only pages overlap slightly so a boundary never hides text.
final class ProofPDF {
    private let context: CGContext
    private(set) var pages = 0
    private var closed = false

    init(_ consumer: CGDataConsumer) throws {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw ImportFailure.unsupportedPDF }
        self.context = context
    }

    func close() {
        if !closed { context.closePDF(); closed = true }
    }

    deinit { close() }

    private func breakRow(_ image: CGImage, end: Int, depth: Int) -> Int? {
        guard let strip = image.cropping(to: CGRect(x: 0, y: end - depth, width: image.width, height: depth)),
              let gray = CGContext(data: nil, width: 256, height: depth, bitsPerComponent: 8, bytesPerRow: 256,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0), let data = gray.data else { return nil }
        gray.draw(strip, in: CGRect(x: 0, y: 0, width: 256, height: depth))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var gap = 0
        for row in (0..<depth).reversed() {
            let offset = row * 256
            let blank = (12..<244).allSatisfy { pixels[offset + $0] > 215 }
            gap = blank ? gap + 1 : 0
            if gap >= 4 { return end - depth + row + 2 }
        }
        return nil
    }

    func append(_ image: CGImage) throws {
        let scale = 540.0 / CGFloat(image.width)
        let capacity = max(1, Int(720 / scale))
        var top = 0
        while top < image.height {
            try Task.checkCancellation()
            let limit = min(image.height, top + capacity)
            let gap = limit < image.height && capacity >= 48
                ? breakRow(image, end: limit, depth: capacity / 8) : nil
            let bottom = gap ?? limit
            guard let part = image.cropping(to: CGRect(x: 0, y: top, width: image.width, height: bottom - top)) else {
                throw ImportFailure.unsupportedPDF
            }
            let height = CGFloat(part.height) * scale
            context.beginPDFPage(nil)
            context.draw(part, in: CGRect(x: 36, y: 756 - height, width: 540, height: height))
            context.endPDFPage()
            pages += 1
            top = bottom < image.height && gap == nil ? bottom - capacity / 20 : bottom
        }
    }
}

struct ReceiptPDFPreview: UIViewRepresentable {
    let document: PDFDocument
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = document
        view.autoScales = true
        view.accessibilityIdentifier = "proofPDF"
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        if view.document !== document { view.document = document; view.autoScales = true }
    }
}

struct ReceiptCoverEditor: View {
    let image: UIImage
    @State var covers: [CGRect]
    let apply: ([CGRect]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Int?
    @State private var drawing = true

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ReceiptImportCanvas(image: image, drawing: drawing && covers.count < 100,
                                    regions: $covers, selected: $selected)
                Text("Drag to cover details. Only the exported copy changes.")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Button(drawing ? "Zoom" : "Draw", systemImage: drawing ? "plus.magnifyingglass" : "pencil") {
                        drawing.toggle()
                    }
                    Spacer()
                    Button("Undo", systemImage: "arrow.uturn.backward") {
                        _ = covers.popLast(); selected = nil
                    }.disabled(covers.isEmpty)
                }.frame(minHeight: 44)
            }.padding(.horizontal)
            .navigationTitle("Hide details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") { apply(covers); dismiss() }.accessibilityIdentifier("applyProofCovers")
                }
            }
        }
    }
}
