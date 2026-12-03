import SwiftUI

struct AtmosphericBackground: View {
    var alignedToWindow = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var systemOpaque

    var body: some View {
        GeometryReader { proxy in
            let window = alignedToWindow ? Self.windowBounds : nil
            let region = proxy.frame(in: .global)
            let dark = scheme == .dark
            let base = dark ? Color(red: 0.102, green: 0.083, blue: 0.072)
                : Color(red: 0.83, green: 0.795, blue: 0.74)
            let ambientLight = dark ? Color.black : Color(red: 0.94, green: 0.94, blue: 0.93)
            ZStack {
                base
                if !ReceiptAccessibility.reduceTransparency(systemOpaque) {
                    Image("WalletAtmosphere")
                        .resizable().scaledToFill()
                        .frame(width: window?.width ?? proxy.size.width, height: window?.height ?? proxy.size.height)
                        .blur(radius: 4, opaque: true)
                        .clipped()
                        .overlay { ambientLight.opacity(dark ? 0.70 : 0.55) }
                        .opacity(dark ? 0.52 : 0.49)
                    LinearGradient(colors: [.clear, base.opacity(0.12), base.opacity(0.46)],
                                   startPoint: .topTrailing, endPoint: .bottomLeading)
                }
            }
            .frame(width: window?.width ?? proxy.size.width, height: window?.height ?? proxy.size.height)
            // The backing beneath the pocket samples the same lighting as the wallet.
            .offset(y: window == nil ? 0 : -region.minY)
        }
        .clipped().allowsHitTesting(false).accessibilityHidden(true)
    }

    private static var windowBounds: CGRect? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)?.bounds
    }
}
