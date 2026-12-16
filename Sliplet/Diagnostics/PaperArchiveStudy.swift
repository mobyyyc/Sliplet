#if DEBUG
import SwiftUI

struct PaperArchiveStudy: View {
    let close: () -> Void

    var body: some View {
        ReceiptAnnualArchive(years: [
            .init(id: 2026, counts: [16, 20, 26, 15, 29, 21, 32, 14, 20, 41, 31, 19], merchantCount: 58),
            .init(id: 2025, counts: [0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], merchantCount: 1)
        ], initialYear: 2026, close: close)
    }
}
#endif
