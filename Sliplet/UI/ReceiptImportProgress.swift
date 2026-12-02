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
        HStack(spacing: 8) {
            ForEach(ReceiptImportStage.allCases, id: \.rawValue) { segment in
                VStack(spacing: 5) {
                    Capsule()
                        .fill(.primary.opacity(0.12))
                        .overlay {
                            Capsule().fill(.primary)
                                .opacity(segment == stage ? 0.9 : segment.rawValue < stage.rawValue ? 0.38 : 0)
                        }
                        .frame(height: 3)
                    Text(segment.title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(segment == stage ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 5)
        .padding(.bottom, 7)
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

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.12 : 0), in: .rect(cornerRadius: 14))
            .foregroundStyle(.primary)
            .opacity(enabled ? 1 : 0.40)
    }
}
