#if DEBUG
import SwiftUI
import UIKit

private enum PreviewWallet: String, CaseIterable, Identifiable {
    case all, favorites, groceries, trip

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All Receipts"
        case .favorites: "Favorites"
        case .groceries: "Groceries"
        case .trip: "Vancouver Trip"
        }
    }

    var color: ReceiptWalletColor {
        switch self {
        case .all, .trip: .brown
        case .favorites: .black
        case .groceries: .ivory
        }
    }

    var merchant: String? {
        switch self {
        case .groceries: "FICTIONAL GROVE"
        case .trip: "FICTIONAL HARBOR"
        default: nil
        }
    }

    var symbol: String? {
        switch self {
        case .favorites: "star.fill"
        case .trip: "airplane"
        default: nil
        }
    }

    func includes(_ receipt: ReceiptRecord) -> Bool {
        switch self {
        case .favorites: receipt.isStarred
        case .all: !receipt.isArchived
        case .groceries, .trip: !receipt.isArchived && receipt.current.fields.merchant == merchant
        }
    }

    func neighbor(_ delta: Int) -> Self? {
        let index = Self.allCases.firstIndex(of: self)! + delta
        guard Self.allCases.indices.contains(index) else { return nil }
        return Self.allCases[index]
    }
}

private final class PreviewWalletPositions {
    var offsets: [PreviewWallet: CGFloat] = [:]
}

struct SyntheticWalletNavigationPreview: View {
    let workspace: ReceiptWorkspace
    let hapticFeedbackEnabled: Bool
    @Namespace private var tiles
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    private enum Route: Hashable { case wallet }
    @State private var path: [Route] = []
    @State private var stageWidth: CGFloat = 1
    @State private var active = PreviewWallet.all
    @State private var positions = PreviewWalletPositions()
    @State private var initialOffset: CGFloat?
    @State private var pendingDelete: ReceiptRecord?
    @State private var didOpenHome = false
    @State private var dragX: CGFloat = 0

    private var reduceMotion: Bool { ReceiptAccessibility.reduceMotion(systemMotion) }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if workspace.receipts.isEmpty && !didOpenHome {
                    if let notice = workspace.notice {
                        ContentUnavailableView("Preview unavailable", systemImage: "tray", description: Text(notice))
                    } else {
                        ProgressView("Preparing sample receipts")
                    }
                } else {
                    overview
                }
            }
            .navigationTitle("Wallets")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Route.self) { _ in
                if reduceMotion { home }
                else { home.navigationTransition(.zoom(sourceID: active.id, in: tiles)) }
            }
        }
        .onChange(of: workspace.receipts.isEmpty, initial: true) { _, empty in
            guard !empty, !didOpenHome else { return }
            didOpenHome = true
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { path = [.wallet] }
        }
        .sensoryFeedback(trigger: active) { _, _ in
            hapticFeedbackEnabled ? .selection : nil
        }
    }

    private var overview: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14),
                                     count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 14) {
                ForEach(PreviewWallet.allCases) { wallet in
                    let count = workspace.receipts.count(where: wallet.includes)
                    Button {
                        changeWallet(to: wallet)
                        path.append(.wallet)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            PreviewWalletArtwork(wallet: wallet, count: count)
                                .frame(height: 94)
                                .matchedTransitionSource(id: wallet.id, in: tiles)
                            Text(wallet.title).font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(count) receipts").font(.subheadline).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(active == wallet ? Color.primary.opacity(0.07) : .clear,
                                    in: .rect(cornerRadius: 22))
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(active == wallet ? [.isSelected] : [])
                    .accessibilityIdentifier("prototypeWallet-\(wallet.id)")
                }
            }
            .padding(16)
        }
        .accessibilityIdentifier("prototypeWalletOverview")
    }

    private var home: some View {
        VStack(spacing: 0) {
            if workspace.flow == .wallet {
                HStack {
                    walletPicker(width: stageWidth)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
            GeometryReader { geometry in
                walletStage(size: geometry.size)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { stageWidth = max(1, $0) }
            }
        }
        .background { AtmosphericBackground().ignoresSafeArea() }
        .navigationTitle(workspace.flow == .wallet ? "" : "Receipt")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbarVisibility(workspace.flow == .wallet ? .hidden : .visible, for: .navigationBar)
        .toolbar {
            if workspace.flow != .wallet {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back", systemImage: "chevron.left", action: workspace.backToWallet)
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("prototypeBackToWallet")
                }
            }
        }
        .alert("Delete receipt?", isPresented: deleteConfirmation, presenting: pendingDelete) { receipt in
            Button("Delete", role: .destructive) {
                pendingDelete = nil
                workspace.deleteReceipt(receipt)
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { _ in
            Text("This removes the receipt and original from the sample wallet.")
        }
    }

    private var deleteConfirmation: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private func walletStage(size: CGSize) -> some View {
        let width = max(1, size.width)
        let x = reduceMotion ? 0 : resistance(dragX)
        return ZStack {
            if x != 0, let neighbor = active.neighbor(x < 0 ? 1 : -1) {
                adjacentArtwork(neighbor, size: size)
                    .offset(x: x + (x < 0 ? width : -width))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            ReceiptWalletScene(workspace: workspace, hapticFeedbackEnabled: hapticFeedbackEnabled,
                               openOverview: { _ in }, openShoppingList: {}, openSavedDrafts: {},
                               editNote: {}, editTags: {}, requestDelete: { pendingDelete = $0 })
                .id(active)
                .environment(\.receiptWalletColor, active.color)
                .environment(\.syntheticWalletPocket, pocketConfiguration(width: width))
                .offset(x: x)
        }
        .clipped()
    }

    private func adjacentArtwork(_ neighbor: PreviewWallet, size: CGSize) -> some View {
        VStack {
            Spacer()
            PreviewWalletArtwork(wallet: neighbor, count: workspace.receipts.count(where: neighbor.includes), fullSize: true)
                .frame(height: 234)
                .padding(20)
        }
        .frame(width: size.width, height: size.height)
    }

    private func pocketConfiguration(width: CGFloat) -> SyntheticWalletPocketConfiguration {
        let wallet = active
        return SyntheticWalletPocketConfiguration(walletID: wallet.id, width: width, initialOffset: initialOffset) { offset in
            positions.offsets[wallet] = offset
        } render: { count in
            AnyView(PreviewWalletPocket(wallet: wallet, count: count, height: 91)
                .gesture(swipe(width: width)))
        }
    }

    private func walletPicker(width: CGFloat) -> some View {
        Button {
            initialOffset = positions.offsets[active]
            path.removeAll()
        } label: {
            HStack(spacing: 6) {
                Text(active.title)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
            }
            .font(.headline)
        }
        .buttonStyle(ReceiptSecondaryStyle())
        .gesture(swipe(width: width))
        .accessibilityLabel(active.title)
        .accessibilityHint("Shows all wallets")
        .accessibilityIdentifier("prototypeWalletPicker")
    }

    private func swipe(width: CGFloat) -> WalletHorizontalPan {
        WalletHorizontalPan { phase, translation, velocity in
            switch phase {
            case .began, .changed:
                guard workspace.flow == .wallet, !workspace.saving else { return }
                dragX = min(width, max(-width, translation))
            case .ended:
                let projected = translation + velocity * 0.14
                let shouldSwitch = abs(translation) >= width * 0.23 ||
                    (abs(translation) > 21 && translation * projected > 0 && abs(projected) >= width * 0.40)
                let direction = translation < 0 ? 1 : -1
                if shouldSwitch, active.neighbor(direction) != nil, !workspace.saving {
                    switchToNeighbor(direction, width: width, startingAt: dragX)
                } else {
                    withAnimation(.smooth(duration: 0.22)) { dragX = 0 }
                }
            case .cancelled, .failed:
                withAnimation(.smooth(duration: 0.22)) { dragX = 0 }
            default: break
            }
        }
    }

    private func resistance(_ offset: CGFloat) -> CGFloat {
        if offset == 0 { return 0 }
        let isEdge = active.neighbor(offset < 0 ? 1 : -1) == nil
        return offset * (isEdge ? 0.15 : 1)
    }

    private func switchToNeighbor(_ delta: Int, width: CGFloat, startingAt start: CGFloat) {
        guard let next = active.neighbor(delta), !workspace.saving,
              workspace.flow == .wallet, path.last == .wallet else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        let slideInOffset = reduceMotion ? 0 : start + CGFloat(delta) * width
        withTransaction(transaction) {
            changeWallet(to: next)
            dragX = slideInOffset
        }
        guard !reduceMotion else { return }
        Task { @MainActor in
            await Task.yield()
            guard active == next && dragX == slideInOffset else { return }
            withAnimation(.smooth(duration: 0.25, extraBounce: 0)) { dragX = 0 }
        }
    }

    private func changeWallet(to next: PreviewWallet) {
        guard active != next else { return }
        initialOffset = positions.offsets[next]
        active = next
        workspace.walletAnchorID = nil
        workspace.walletAnchorY = nil
        workspace.applyBrowseFilters(merchant: next.merchant.map(ReceiptHistoryChoice.value) ?? .all,
                                     month: .all, archived: next == .favorites,
                                     scope: next == .favorites ? "Starred" : "All receipts")
        workspace.walletFocus = nil
        workspace.walletScrollOffset = initialOffset
    }
}

private struct WalletHorizontalPan: UIGestureRecognizerRepresentable {
    var handle: (UIGestureRecognizer.State, CGFloat, CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view?.window)
            return abs(velocity.x) > abs(velocity.y) * 1.35
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let window = recognizer.view?.window
        handle(recognizer.state, recognizer.translation(in: window).x, recognizer.velocity(in: window).x)
    }
}

private struct PreviewWalletArtwork: View {
    let wallet: PreviewWallet
    let count: Int
    var fullSize = false

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack(alignment: .bottom) {
                WalletBackPanel().frame(height: height * 0.59)
                if count > 0 {
                    paper(width: geometry.size.width * 0.75, height: height * 0.67)
                        .rotationEffect(.degrees(-5))
                        .offset(x: -geometry.size.width * 0.045, y: -height * 0.28)
                    if count > 1 {
                        paper(width: geometry.size.width * 0.75, height: height * 0.67)
                            .rotationEffect(.degrees(3))
                            .offset(x: geometry.size.width * 0.04, y: -height * 0.24)
                    }
                }
                if fullSize {
                    PreviewWalletPocket(wallet: wallet, count: count, height: 91)
                } else {
                    LeatherWalletSurface().frame(height: height * 0.51)
                        .overlay(alignment: .bottomTrailing) {
                            if let symbol = wallet.symbol {
                                Image(systemName: symbol).font(.caption)
                                    .foregroundStyle(wallet.color == .ivory ? .black : .white)
                                    .padding(12)
                            }
                        }
                }
            }
        }
        .environment(\.receiptWalletColor, wallet.color)
        .accessibilityHidden(true)
    }

    private func paper(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Color(red: 0.98, green: 0.95, blue: 0.89))
            .overlay {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach([0.62, 0.84, 0.72], id: \.self) { length in
                        Capsule().fill(.black.opacity(0.13)).frame(width: width * length * 0.74, height: 1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: width, height: height)
            .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
    }
}

private struct PreviewWalletPocket: View {
    let wallet: PreviewWallet
    let count: Int
    let height: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(wallet.title).font(.system(.title2, design: .serif, weight: .semibold))
                Text("\(count) receipts").font(.subheadline)
            }
            Spacer()
            if let symbol = wallet.symbol { Image(systemName: symbol).font(.headline).accessibilityHidden(true) }
        }
        .foregroundStyle(wallet.color == .ivory ? .black : .white)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(minHeight: height)
        .background { LeatherWalletSurface() }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("prototypeLeatherPocket")
    }
}

struct SyntheticWalletPocketConfiguration: Equatable {
    let walletID: String
    let width: CGFloat
    let initialOffset: CGFloat?
    let trackOffset: (CGFloat) -> Void
    let render: (Int) -> AnyView

    static func == (lhs: Self, rhs: Self) -> Bool {
        // The renderer captures the same mounted preview's gesture state.
        lhs.walletID == rhs.walletID && lhs.width == rhs.width && lhs.initialOffset == rhs.initialOffset
    }
}

extension EnvironmentValues {
    @Entry var syntheticWalletPocket: SyntheticWalletPocketConfiguration?
}
#endif
