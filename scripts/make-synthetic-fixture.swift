// Run with the macOS Swift toolchain. Contains only fictional, non-personal text.
import AppKit
import Foundation

func render(_ lines: [String], into name: String, height: Int, top: Int, lineHeight: Int, fontSize: CGFloat) throws {
    let width = 1000
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor.white.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
        .foregroundColor: NSColor.black
    ]
    for (index, line) in lines.enumerated() {
        (line as NSString).draw(at: NSPoint(x: 70, y: top - index * lineHeight), withAttributes: attributes)
    }
    let url = URL(fileURLWithPath: "Sliplet/Resources/\(name).png")
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}

try render(["SYNTHETIC STORE", "TEST ITEM      12.34", "TOTAL          12.34"],
           into: "synthetic-receipt", height: 600, top: 450, lineHeight: 130, fontSize: 52)

try render([
    "SAMPLE CORNER MARKET",
    "2026-10-08                  CAD",
    "",
    "OAT MILK                   4.99",
    "APPLES                     3.45",
    "SPARKLING WATER            1.50",
    "",
    "SUBTOTAL                   9.94",
    "TAX                        0.20",
    "TOTAL                     10.14",
    "",
    "SAMPLE - NOT A PURCHASE"
], into: "sample-receipt", height: 1120, top: 990, lineHeight: 81, fontSize: 44)
