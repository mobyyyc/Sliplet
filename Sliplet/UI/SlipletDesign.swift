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

private struct SlipIconTile: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var size = 30
    func body(content: Content) -> some View {
        let edge = min(size, 40)
        content.font(.system(size: edge * 0.54, weight: .medium))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(.primary)
            .frame(width: edge, height: edge)
            .background(.primary.opacity(0.065), in: .rect(cornerRadius: edge * 0.32))
            .accessibilityHidden(true)
    }
}

struct SlipGlyph: View {
    let symbol: String
    var body: some View { Image(systemName: symbol).modifier(SlipIconTile()) }
}

struct SlipSettingsRow: View {
    let title: LocalizedStringKey
    let symbol: String
    let detail: LocalizedStringKey

    var body: some View {
        HStack(spacing: 12) {
            SlipGlyph(symbol: symbol)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct SlipSettingsLabel: LabelStyle {
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
                configuration.icon.modifier(SlipIconTile())
            }
            configuration.title.font(.body).fixedSize(horizontal: false, vertical: true)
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

extension View {
    /// Keep keyboard tracking native, including when a drag starts in a sheet.
    func slipEditorScrolling() -> some View {
        scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .vertical)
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

/// Preserve the locale's currency position, signs and grouping.
struct SpendingAmount: View {
    let value: String
    let code: String
    var prominent = false
    var amountFont: Font = .headline

    var body: some View {
        var content = AttributedString(value)
        if let range = content.range(of: code) {
            content[range].font = prominent ? .headline : .caption.weight(.medium)
            content[range].foregroundColor = .secondary
        }
        return Text(content)
            .font(prominent ? .largeTitle.bold() : amountFont)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.45)
            .accessibilityLabel(value)
    }
}

struct SlipLoading: View {
    let title: LocalizedStringKey
    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        ProgressView { Text(title).font(.subheadline).foregroundStyle(.secondary) }
            .multilineTextAlignment(.center)
            .padding(20)
            .accessibilityElement(children: .combine)
    }
}
