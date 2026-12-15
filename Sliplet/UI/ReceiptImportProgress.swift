import SwiftUI

enum ReceiptImportStage: Int, CaseIterable {
    case photo, read, review

    var title: LocalizedStringKey {
        switch self {
        case .photo: "Photo"
        case .read: "Read"
        case .review: "Review"
        }
    }

    var accessibilityStatus: Text {
        switch self {
        case .photo: Text("Photo, step 1 of 3")
        case .read: Text("Read, step 2 of 3")
        case .review: Text("Review, step 3 of 3")
        }
    }
}

/// The same three stages cover both reading methods. A stage describes the work
/// the user is doing, including consent, without estimating recognition progress.
struct ReceiptImportProgress: View {
    let stage: ReceiptImportStage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            ForEach(ReceiptImportStage.allCases, id: \.rawValue) { segment in
                let active = segment == stage
                let complete = segment.rawValue < stage.rawValue
                HStack(spacing: 5) {
                    ZStack {
                        Circle().fill(active ? Color.primary : Color.primary.opacity(0.08))
                        Group {
                            if complete { Image(systemName: "checkmark") }
                            else { Text(String(segment.rawValue + 1)) }
                        }
                        .font(.caption2.bold().monospacedDigit())
                        .foregroundStyle(active ? Color(uiColor: .systemBackground) : Color.primary)
                    }
                    .frame(width: 20, height: 20)
                    Text(segment.title)
                        .font(.caption.weight(active ? .semibold : .medium))
                        .foregroundStyle(active ? .primary : .secondary)
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
                .layoutPriority(1)
                if segment != .review {
                    Capsule().fill(.primary.opacity(complete ? 0.48 : 0.14)).frame(height: 2)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 7)
        .padding(.bottom, 9)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(ReceiptAccessibility.reduceMotion(reduceMotion) ? nil : .easeInOut(duration: 0.24), value: stage)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Import progress")
        .accessibilityValue(stage.accessibilityStatus)
        .accessibilityIdentifier("receiptImportProgress")
    }
}

struct ReceiptImportSurface: ViewModifier {
    var radius: CGFloat = 18
    var capsule = false

    func body(content: Content) -> some View {
        let shape = capsule ? AnyShape(Capsule()) : AnyShape(RoundedRectangle(cornerRadius: radius))
        content
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay {
                shape.stroke(.primary.opacity(0.10), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

struct ReceiptImportToolStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.12 : 0), in: .rect(cornerRadius: 14))
            .animation(configuration.isPressed || ReceiptAccessibility.reduceMotion(reduceMotion)
                       ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
            .foregroundStyle(.primary)
            .opacity(enabled ? 1 : 0.40)
    }
}
