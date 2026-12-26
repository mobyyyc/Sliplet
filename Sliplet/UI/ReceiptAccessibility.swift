import SwiftUI

/// System values drive production. Debug-only preview flags exercise the same branches without OS changes.
@MainActor enum ReceiptAccessibility {
    static func reduceMotion(_ system: Bool) -> Bool {
        #if DEBUG
        if SyntheticNativePreview.enabled && ProcessInfo.processInfo.arguments.contains("--t05-reduce-motion") { return true }
        #endif
        return system
    }
    static func reduceTransparency(_ system: Bool) -> Bool {
        #if DEBUG
        if SyntheticNativePreview.enabled && ProcessInfo.processInfo.arguments.contains("--t05-opaque") { return true }
        #endif
        return system
    }
    static func contrast(_ system: ColorSchemeContrast) -> ColorSchemeContrast {
        #if DEBUG
        if SyntheticNativePreview.enabled && ProcessInfo.processInfo.arguments.contains("--t05-contrast") { return .increased }
        #endif
        return system
    }
}

struct ReceiptProminentStyle: PrimitiveButtonStyle {
    @Environment(\.accessibilityReduceTransparency) private var systemOpaque
    @Environment(\.colorSchemeContrast) private var systemContrast
    func makeBody(configuration: Configuration) -> some View {
        let button = Button(role: configuration.role, action: configuration.trigger) {
            configuration.label.fontWeight(.semibold).frame(minHeight: 30)
        }.buttonBorderShape(.capsule)
        if ReceiptAccessibility.reduceTransparency(systemOpaque) || ReceiptAccessibility.contrast(systemContrast) == .increased {
            button.buttonStyle(.borderedProminent).foregroundStyle(Color(uiColor: .systemBackground)).controlSize(.regular)
        } else { button.buttonStyle(.glassProminent).foregroundStyle(Color(uiColor: .systemBackground)).controlSize(.regular) }
    }
}

/// Native glass actions share a comfortable gap above the home indicator. The safe-area
/// bar reserves their height and supplies the system scroll edge effect, without a solid panel.
struct ReceiptActionBarLayout: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.body).controlSize(.regular)
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
            .frame(maxWidth: .infinity)
    }
}

struct ReceiptSecondaryStyle: PrimitiveButtonStyle {
    var circular = false
    var diameter: CGFloat = 44
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        let solid = ReceiptAccessibility.reduceTransparency(opaque) || ReceiptAccessibility.contrast(contrast) == .increased
        if circular {
            let button = Button(role: configuration.role, action: configuration.trigger) {
                configuration.label.frame(width: diameter, height: diameter).contentShape(Circle())
            }.buttonStyle(.plain).foregroundStyle(.primary).opacity(enabled ? 1 : 0.4)
            if solid {
                button.background { Circle().fill(Color(uiColor: .secondarySystemGroupedBackground)) }
                    .overlay { Circle().stroke(.primary.opacity(0.35), lineWidth: 1) }
            } else {
                button.glassEffect(.regular.interactive(), in: .circle)
            }
        } else {
            let button = Button(role: configuration.role, action: configuration.trigger) {
                configuration.label.frame(minHeight: 30)
            }.buttonBorderShape(.capsule)
            if solid { button.buttonStyle(.bordered).controlSize(.regular) }
            else { button.buttonStyle(.glass).controlSize(.regular) }
        }
    }
}

/// Retain native button sizing; stack paired actions when their labels no longer fit.
struct ReceiptPairedActions<Secondary: View, Primary: View>: View {
    let secondary: Secondary
    let primary: Primary
    init(@ViewBuilder secondary: () -> Secondary, @ViewBuilder primary: () -> Primary) {
        self.secondary = secondary(); self.primary = primary()
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { secondary; primary }.fixedSize(horizontal: true, vertical: false)
            VStack(spacing: 12) { secondary; primary }
        }.frame(maxWidth: .infinity)
    }
}

/// Settings values stack at accessibility sizes instead of truncating inside a row.
struct ReceiptAdaptiveLabeledContentStyle: LabeledContentStyle {
    var alignment: VerticalAlignment = .top
    @Environment(\.dynamicTypeSize) private var typeSize
    func makeBody(configuration: Configuration) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                configuration.label.font(.subheadline).foregroundStyle(.secondary)
                configuration.content.foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: alignment, spacing: 16) {
                configuration.label
                Spacer(minLength: 0)
                configuration.content.foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
