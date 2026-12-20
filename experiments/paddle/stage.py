"""Stage only the shared receipt types and the synthetic test into a disposable demo checkout."""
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
