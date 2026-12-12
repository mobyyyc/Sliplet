import SwiftUI

/// Use the paper's perforation to separate a primary value from supporting details.
struct SlipPerforation: View {
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height / 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        .frame(height: 1)
        .opacity(ReceiptAccessibility.contrast(contrast) == .increased ? 0.6 : 0.24)
        .accessibilityHidden(true)
    }
}

struct SlipGlyph: View {
    let symbol: String
    @ScaledMetric(relativeTo: .body) private var size = 30
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: min(size, 40) * 0.54, weight: .medium))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(.primary)
            .frame(width: min(size, 40), height: min(size, 40))
            .background(.primary.opacity(0.065), in: .rect(cornerRadius: min(size, 40) * 0.32))
            .accessibilityHidden(true)
    }
}

struct SlipSettingsLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon.font(.body.weight(.medium))
                .frame(width: 30, height: 30)
                .background(.primary.opacity(0.065), in: .rect(cornerRadius: 9))
                .accessibilityHidden(true)
            configuration.title
        }
    }
}

/// Draw progress in the existing row instead of allocating another full-width control.
struct SlipMeter: View {
    let fraction: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Capsule().fill(.primary.opacity(0.09))
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule().fill(.primary.opacity(0.65))
                        .frame(width: geometry.size.width * min(1, max(0, fraction)))
                }
            }
            .frame(height: 3)
            .animation(ReceiptAccessibility.reduceMotion(reduceMotion) ? nil : .smooth(duration: 0.24), value: fraction)
            .accessibilityHidden(true)
    }
}

struct SlipPanel: ViewModifier {
    var radius: CGFloat = 20
    var selected = false
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay {
                shape.strokeBorder(.primary.opacity(selected ? 0.62 : ReceiptAccessibility.contrast(contrast) == .increased ? 0.35 : 0.08),
                                   lineWidth: selected ? 1.5 : 0.75)
                    .allowsHitTesting(false)
            }
    }
}

struct SlipPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        let still = ReceiptAccessibility.reduceMotion(reduceMotion)
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 0.977 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(still ? nil : .smooth(duration: configuration.isPressed ? 0.1 : 0.2), value: configuration.isPressed)
    }
}
