import SwiftUI

struct AtmosphericBackground: View {
    var alignedToWindow = false
    var softLighting = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let bounds = alignedToWindow ? Self.windowBounds : nil
            let region = proxy.frame(in: .global)
            Image("WalletAtmosphere")
                .resizable()
                .scaledToFill()
                .frame(width: bounds?.width ?? proxy.size.width, height: bounds?.height ?? proxy.size.height)
                .blur(radius: 4, opaque: true)
                .clipped()
                // This region spans the wallet’s width. Keep the image moving horizontally with the page.
                .offset(y: bounds == nil ? 0 : -region.minY)
                .overlay {
                    if softLighting {
                        (scheme == .dark ? Color.black : Color(red: 0.94, green: 0.94, blue: 0.93))
                            .opacity(scheme == .dark ? 0.70 : 0.55)
                    }
                }
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }

    private static var windowBounds: CGRect? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)?.bounds
    }
}
