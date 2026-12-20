"""Stage shared receipt types and simulator tests into a disposable demo checkout."""
from pathlib import Path
import sys

here = Path(__file__).resolve().parent
lab = Path(sys.argv[1])
domain = (here.parents[1] / "Sliplet/Domain/Receipt.swift").read_text()
def section(start, end):
    return domain[domain.index(start):domain.index(end, domain.index(start))]
types = section("enum ReceiptValidationError:", "struct ReceiptDate:") + section("struct ReceiptOCRBox:", "struct ReceiptExtractionIssue:")
(lab / "PaddleOCRDemoTests/OCRBenchmarkTests.swift").write_text((here / "PaddleReceiptProbe.swift").read_text() + "\n" + types)
(lab / "PaddleOCRDemo/App/PaddleOCRDemoApp.swift").write_text("""
import SwiftUI
@main struct ProbeHost: App {
    var body: some Scene { WindowGroup { Color.clear } }
}
""")
engine = lab / "PaddleOCRDemo/Engine/OCREngine.swift"
s = engine.read_text()
if "// Sliplet cancellation" not in s:
    for marker in ["for (index, box) in sortedBoxes.enumerated() {", "while chunkStart < sortedForInference.count {"]:
        assert s.count(marker) == 1
        s = s.replace(marker, marker + "\n            try Task.checkCancellation() // Sliplet cancellation")
    # Bound the number and retained pixel storage of rectified crops.
    s = s.replace("var lines: [LineCrop] = []", """guard sortedBoxes.count <= 500 else { throw CocoaError(.fileReadTooLarge) }
        var remainingBytes = 64 * 1024 * 1024
        var lines: [LineCrop] = []""")
    s = s.replace("let h = max(croppedImage.height, 1)", """remainingBytes -= croppedImage.bytesPerRow * croppedImage.height
            guard remainingBytes >= 0 else { throw CocoaError(.fileReadTooLarge) }
            let h = max(croppedImage.height, 1)""")
    assert "remainingBytes -=" in s
    engine.write_text(s)

with (lab / "PaddleOCRDemoTests/OCRBenchmarkTests.swift").open("a") as test:
    test.write((here.parents[1] / "SlipletTests/ComparisonChannel.swift").read_text())
    test.write((here / "PairedReplay.swift").read_text())

# The pinned demo converts the entire page to BGR for every detected line.
# Reuse those identical bytes for this page only, keeping OpenCV's warp unchanged.
crop = engine.with_name("QuadTextCrop.swift")
source = crop.read_text()
if "static func pageBytes" not in source:
    assert source.count("let srcPixels = try extractBGRPixels(from: image)") == 1
    assert source.count("Data(srcPixels),") == 1
    source = source.replace("static func crop(_ image: CGImage, polygon:", """static func pageBytes(_ image: CGImage) throws -> Data {
        try Data(extractBGRPixels(from: image))
    }

    static func crop(_ image: CGImage, page: Data, polygon:""")
    source = source.replace("let srcPixels = try extractBGRPixels(from: image)", "")
    crop.write_text(source.replace("Data(srcPixels),", "page,"))
    s = engine.read_text()
    marker = "for (index, box) in sortedBoxes.enumerated() {"
    assert s.count(marker) == 1 and s.count("QuadTextCrop.crop(sourceImage, polygon:") == 1
    s = s.replace(marker, "try Task.checkCancellation()\n        let page = try QuadTextCrop.pageBytes(sourceImage)\n        " + marker)
    engine.write_text(s.replace("QuadTextCrop.crop(sourceImage, polygon:", "QuadTextCrop.crop(sourceImage, page: page, polygon:"))
