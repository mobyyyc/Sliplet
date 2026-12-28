import AppIntents
import SwiftUI
import WidgetKit

@main struct ReceiptControls: WidgetBundle {
    var body: some Widget { ReceiptControl() }
}

struct ReceiptControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.mobyyyc.RcpLens.scan") {
            ControlWidgetButton(action: CaptureReceiptIntent()) {
                Label("Scan receipt", systemImage: "viewfinder")
            }
        }
        .displayName("Scan receipt")
        .description("Open the Sliplet camera to photograph a receipt.")
    }
}
