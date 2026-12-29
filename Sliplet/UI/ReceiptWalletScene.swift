import SwiftUI
import UIKit

/// Monotone screen-space projection: widest spacing in the reading zone, tight spacing at the pocket.
struct ReceiptStackProjection {
    let anchor: CGFloat
    let readingY: CGFloat
    let viewportHeight: CGFloat
    /// The heading travels with its first paper. At the peak of the projection
    /// its center is the reading line shifted by their shared screen offsets.
    func sectionFeedbackY(headingCenterShift: CGFloat, endPull: CGFloat) -> CGFloat {
        readingY + headingCenterShift - endPull
    }
    private let minimum: CGFloat = 48 / ReceiptWalletLayout.pitch
    private let amplitude: CGFloat = (150 - 48) / ReceiptWalletLayout.pitch
    private let width: CGFloat
    private let focus: CGFloat
    private let anchorCurve: CGFloat

    var logicalReadingY: CGFloat { focus }

    init(viewportHeight: CGFloat, readingY: CGFloat, anchor: CGFloat) {
        self.viewportHeight = viewportHeight; self.readingY = readingY; self.anchor = anchor
        width = max(60, min(130, viewportHeight * 0.15))
        var low: CGFloat = -4000, high: CGFloat = 4000
        for _ in 0..<40 {
            let distance = (low + high) / 2
            let span = minimum * distance + amplitude * width * tanh(distance / width)
            if span < anchor - readingY { low = distance } else { high = distance }
        }
        focus = anchor - (low + high) / 2
        anchorCurve = tanh((anchor - focus) / width)
    }
    func position(_ logicalY: CGFloat) -> CGFloat {
        anchor + minimum * (logicalY - anchor)
        + amplitude * width * (tanh((logicalY - focus) / width) - anchorCurve)
    }
    func logicalPosition(_ displayedY: CGFloat) -> CGFloat {
        var low = anchor - 20_000, high = anchor + 20_000
        for _ in 0..<44 {
            let middle = (low + high) / 2
            if position(middle) < displayedY { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }
    func displayedPosition(_ logicalY: CGFloat, endPull: CGFloat) -> CGFloat {
        // Beyond the last receipt, preserve the shared paper-and-wallet rubber band.
        position(logicalY + endPull) - endPull
    }
    /// Taper above the reading line and continue until the paper clears the screen.
    func paperScale(at y: CGFloat, topInset: CGFloat, paperHeight: CGFloat) -> CGFloat {
        let screenTop = -topInset
        let scaleAtTop: CGFloat = 0.94
        let scaleAtExit: CGFloat = 0.82
        let depth: CGFloat
        let start: CGFloat
        let end: CGFloat
        if y < screenTop {
            // At this distance the scaled paper's bottom has reached the top edge.
            let exitDistance = max(1, paperHeight * scaleAtExit)
            depth = min(1, (screenTop - y) / exitDistance)
            start = scaleAtTop
            end = scaleAtExit
        } else {
            depth = min(1, max(0, (readingY - y) / max(1, readingY - screenTop)))
            start = 1
            end = scaleAtTop
        }
        return start + (end - start) * depth * depth * (3 - 2 * depth)
    }
    func visibleIndices(baseY: CGFloat, count: Int, endPull: CGFloat) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let start = Int(floor((logicalPosition(-300 + endPull) - endPull - baseY) / ReceiptWalletLayout.pitch))
        let end = Int(ceil((logicalPosition(viewportHeight + 60 + endPull) - endPull - baseY) / ReceiptWalletLayout.pitch)) + 1
        let first = max(0, min(count, start)), last = max(first, min(count, end))
        return first..<last
    }
}

/// Distances are calculated from frozen screen rectangles, never chronological indices.
struct ReceiptDepartureGeometry {
    static func travel(frame: CGRect, selected: CGRect, viewportHeight: CGFloat,
                       topInset: CGFloat, bottomInset: CGFloat) -> CGFloat {
        let shadowMargin: CGFloat = 48
        if frame.minY < selected.minY {
            return -max(shadowMargin, frame.maxY + topInset + shadowMargin)
        }
        return max(shadowMargin, viewportHeight + bottomInset + shadowMargin - frame.minY)
    }
}

/// Let the surrounding stack recede before the expanded text comes into focus.
/// A shared progress value also reverses cleanly if Back interrupts the lift.
private struct WalletRetreat: ViewModifier, Animatable {
    var progress: CGFloat
    let distance: CGFloat
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let t = min(1, max(0, progress / 0.54))
        content.offset(y: distance * t)
            .opacity(1 - t * t * (3 - 2 * t))
    }
}

private struct WalletStackOrigin: Equatable {
    let revision: UUID
    let y: CGFloat
}

/// The layout stays at full size. Live, departing and lifted previews share the
/// same uniform transform, anchored at the center of the paper's top edge.
struct ReceiptWalletPaperPose {
    let frame: CGRect
    let scale: CGFloat
    let tilt: Double

    var scaledFrame: CGRect {
        let width = frame.width * scale
        return CGRect(x: frame.midX - width / 2, y: frame.minY,
                      width: width, height: frame.height * scale)
    }

    func offsetBy(dx: CGFloat, dy: CGFloat) -> Self {
        Self(frame: frame.offsetBy(dx: dx, dy: dy), scale: scale, tilt: tilt)
    }
}

private struct WalletDepartingPaper: Identifiable {
    let record: ReceiptRecord
    let preview: ReceiptWalletPreview
    let index: Int
    let pose: ReceiptWalletPaperPose
    let travel: CGFloat
    var id: UUID { record.id }
}

@MainActor private final class WalletScrollTracking {
    var sectionCursor = ReceiptWalletSectionCursor()
    var lastSectionFeedback: ContinuousClock.Instant?
    private var cachedProjection: ReceiptStackProjection?
    private var restingPaperBounds: Range<CGFloat>?

    func projection(viewportHeight: CGFloat, readingY: CGFloat, anchor: CGFloat) -> ReceiptStackProjection {
        if let cachedProjection, cachedProjection.viewportHeight == viewportHeight,
           cachedProjection.readingY == readingY, cachedProjection.anchor == anchor { return cachedProjection }
        let projection = ReceiptStackProjection(viewportHeight: viewportHeight, readingY: readingY, anchor: anchor)
        cachedProjection = projection
        restingPaperBounds = nil
        return projection
    }

    func paperBounds(for curve: ReceiptStackProjection, endPull: CGFloat) -> Range<CGFloat> {
        if endPull == 0, let restingPaperBounds { return restingPaperBounds }
        let lower = curve.logicalPosition(-300 + endPull) - endPull
        let upper = curve.logicalPosition(curve.viewportHeight + 100 + endPull) - endPull
        let bounds = lower..<upper
        if endPull == 0 { restingPaperBounds = bounds }
        return bounds
    }
}

/// One retained scene: papers leave in their screen order while the selected paper lifts in place.
struct ReceiptWalletScene: View {
    @Bindable var workspace: ReceiptWorkspace
    let hapticFeedbackEnabled: Bool
    var openOverview: (String?) -> Void
    var openShoppingList: () -> Void
    var editNote: () -> Void
    var editTags: () -> Void
    var requestDelete: (ReceiptRecord) -> Void
    var page: ReceiptWalletSummary?
    var paging: ReceiptWalletPaging?
    var adjacent: ReceiptWorkspace.WalletPapers?
    var directLaunch = false
    @State private var rising = false
    private var launchCandidate: Bool {
        workspace.firstWalletPresentation && adjacent == nil && page?.scope == workspace.walletScope &&
        !directLaunch && !reduceMotion && !workspace.searching && workspace.flow == .wallet &&
        workspace.walletFocus == nil && !workspace.privacyCovered && !records.isEmpty
    }
    #if DEBUG
    @Environment(\.syntheticWalletPocket) private var syntheticWalletPocket
    #endif
    @State private var presented: ReceiptRecord?
    @State private var expanded = false
    @State private var readerSettled = false
    @State private var origin = ReceiptWalletPaperPose(frame: .zero, scale: 1, tilt: 0)
    @State private var walletSceneOrigin = CGPoint.zero
    @State private var departingPapers: [WalletDepartingPaper] = []
    @State private var retainedRecords: [ReceiptRecord]?
    @State private var retainedLayout: ReceiptWalletLayout?
    @State private var positioned = false
    @State private var selectedLayer = 1
    @State private var walletTravel: CGFloat = 0
    @State private var walletFrame = CGRect.zero
    @State private var walletHeight: CGFloat = 110
    @State private var endBounce: CGFloat = 0
    @State private var scrollOffset: CGFloat = 0
    @State private var walletScroll = ScrollPosition()
    @State private var openingOffset: CGFloat = 0
    @State private var searchPosition: WalletSearchPosition?
    private struct WalletSearchPosition {
        let offset: CGFloat
        let receiptIDs: [UUID]
    }
    @State private var jumpToNewest = 0
    @State private var stackSceneY: CGFloat?
    @State private var tracking = WalletScrollTracking()
    @State private var paperArtwork: WalletPaperArtwork?
    @State private var walletScrollPhase: ScrollPhase = .idle
    @State private var sectionFeedback = 0
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .body) private var accessiblePaperHeight: CGFloat = 190
    @ScaledMetric(relativeTo: .caption) private var accessibleHeadingHeight = ReceiptWalletLayout.headingHeight
    private let tuckedDepth: CGFloat = 32
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    @Environment(\.accessibilityReduceTransparency) private var systemOpaque
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.receiptPaperAppearance) private var paperAppearance
    @State private var revealedID: UUID?
    private var reduceMotion: Bool { ReceiptAccessibility.reduceMotion(systemMotion) }
    private var selectedID: UUID? {
        adjacent == nil && !workspace.searching && !workspace.openedFromSavedDraftShortcut && [.detail, .review].contains(workspace.flow) ? workspace.selected?.id : nil
    }
    private var records: [ReceiptRecord] { retainedRecords ?? adjacent?.records ?? workspace.walletReceipts }
    private var showsPocket: Bool { !records.isEmpty || page.map { $0.scope != .all } == true }
    private var layout: ReceiptWalletLayout { retainedLayout ?? adjacent?.layout ?? workspace.walletLayout }
    private var paperMotion: Animation { reduceMotion ? motion : .timingCurve(0.35, 0.0, 0.44, 1.0, duration: 0.42) }
    private var motion: Animation { reduceMotion ? .easeOut(duration: 0.12) : .easeInOut(duration: 0.38) }
    // A bounded follow-through in both directions. Overscroll moves the leather at
    // 22% of the paper's end pull; normal scrolling adds at most 22 points of drift.
    private var pocketMotion: CGFloat { reduceMotion ? 0 : -22 * tanh(scrollOffset / 400) - endBounce * 0.22 }
    private var elastic: Bool { !reduceMotion && !typeSize.isAccessibilitySize }

    private var previewHeight: CGFloat {
        // The accessibility preview only contains the header. Leave the newest
        // merchant below the toolbar even at the largest text size.
        typeSize.isAccessibilitySize ? min(350, accessiblePaperHeight) : ReceiptWalletLayout.paperHeight
    }
    private var headingHeight: CGFloat { typeSize.isAccessibilitySize ? accessibleHeadingHeight : ReceiptWalletLayout.headingHeight }
    private var plainLayout: ReceiptWalletPlainLayout {
        ReceiptWalletPlainLayout(grouped: layout, paperHeight: previewHeight, headingHeight: headingHeight)
    }
    private var contentHeight: CGFloat { elastic ? layout.height : plainLayout.height }
    private func offset(_ index: Int) -> CGFloat { elastic ? layout.offsets[index] : plainLayout.offset(index) }

    var body: some View {
        GeometryReader { geometry in
            let viewportHeight = geometry.size.height
            let screenBottom = viewportHeight + geometry.safeAreaInsets.bottom
            // Only the part of the paper already inside the leather is clipped.
            let pocketTop = viewportHeight - 20 - walletHeight + pocketMotion
            let pocketCut = pocketTop + walletHeight / 2
            // The Wallets capsule floats above the bottom bar's layout bounds.
            let emptyCut = max(0, viewportHeight - 32)
            let artworkStyle: WalletPaperArtwork.Style? = records.isEmpty ? nil : .init(
                size: paperSize(in: geometry),
                scale: displayScale,
                appearance: paperAppearance,
                scheme: paperAppearance.paperScheme(in: colorScheme),
                increasedContrast: ReceiptAccessibility.contrast(systemContrast) == .increased)
            let artwork = paperArtwork?.style == artworkStyle ? paperArtwork : nil
            let sceneOrigin = presented == nil ? .zero : geometry.frame(in: .global).origin
            let walletShift = CGSize(width: walletSceneOrigin.x - sceneOrigin.x,
                                     height: walletSceneOrigin.y - sceneOrigin.y)
            ZStack(alignment: .topLeading) {
                if showsPocket {
                    walletBack(in: geometry)
                        .offset(x: 20, y: geometry.size.height - walletHeight - 32 + pocketMotion)
                        .opacity(presented == nil ? 1 : 0)
                        .zIndex(-1)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            if records.isEmpty {
                                let compact = typeSize.isAccessibilitySize || geometry.size.height < 720
                                VStack(spacing: compact ? 12 : 20) {
                                    if !typeSize.isAccessibilitySize {
                                        EmptyWalletArtwork().frame(width: 240, height: 190)
                                            .scaleEffect(compact ? 0.65 : 1)
                                            .frame(height: compact ? 126 : 190)
                                    }
                                    VStack(spacing: 10) {
                                        Text(emptyWalletTitle).font(.title2.weight(.semibold))
                                        Group {
                                            if page?.scope == .favorites && !workspace.hasBrowseFilters {
                                                Text("Star a receipt to see it here.")
                                            } else if let page, case .collection = page.scope, !workspace.hasBrowseFilters {
                                                Text("Add receipts from search or a receipt’s options.")
                                            } else if workspace.hasBrowseFilters {
                                                Text("Try changing or clearing your filters.")
                                            } else if workspace.hasPendingImport && workspace.quickRead == .queued {
                                                Text("Reading on device. Review the photo before saving.")
                                            } else if workspace.reviewInboxCount > 0 {
                                                Text("Tap To review to continue.")
                                            } else {
                                                if typeSize.isAccessibilitySize {
                                                    Text("Tap + to scan or import.")
                                                } else {
                                                    Text("Tap + to scan a receipt or choose one from Photos or Files.")
                                                }
                                            }
                                        }.font(.subheadline).foregroundStyle(.secondary)
                                        if workspace.hasBrowseFilters { Button("Clear filters", action: workspace.resetBrowseFilters).buttonStyle(ReceiptSecondaryStyle()) }
                                    }
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 320)
                                    .fixedSize(horizontal: false, vertical: true)
                                    if !showsPocket {
                                        Button(action: openShoppingList) {
                                            Group {
                                                if typeSize.isAccessibilitySize {
                                                    Text("Shopping List")
                                                } else {
                                                    Label("Shopping List", systemImage: "checklist")
                                                }
                                            }
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.secondary)
                                            .frame(minHeight: 44)
                                            .contentShape(.rect)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("openShoppingList", isEnabled: adjacent == nil)
                                    }
                                    VStack(spacing: 0) {
                                        if workspace.canTrySampleReceipt {
                                            Button(action: workspace.trySampleReceipt) {
                                                Label("Try a sample receipt", systemImage: "doc.text")
                                                    .font(.body.weight(.medium))
                                                    .multilineTextAlignment(.center)
                                                    .padding(.horizontal, 8)
                                                    .frame(minHeight: 44)
                                                    .contentShape(.rect)
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityHint("Reads a fictional receipt on this device")
                                            .accessibilityIdentifier("trySampleReceipt")
                                        }
                                        if !showsPocket {
                                            Label("Private · on this device", systemImage: "lock")
                                                .font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
                                        }
                                    }
                                }
                                .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : 20).padding(.vertical, compact ? 16 : 28)
                                .frame(maxWidth: .infinity, minHeight: max(0, geometry.size.height - 140))
                                .opacity(selectedID == nil ? 1 : 0)
                                if let notice = workspace.notice {
                                    Text(notice).font(.footnote).padding(.top, 24).opacity(selectedID == nil ? 1 : 0)
                                }
                            } else {
                                paperStack(in: geometry, artwork: artwork)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                                    if !positioned, !records.isEmpty, height > 0 {
                                        positioned = true
                                        var transaction = Transaction(animation: nil)
                                        transaction.disablesAnimations = true
                                        withTransaction(transaction) {
                                            if adjacent == nil, let focus = workspace.walletFocus, layout.indexByID[focus.receiptID] != nil {
                                                let target = focusOffset(focus, geometry: geometry, calibration: 0)
                                                walletScroll.scrollTo(y: target); workspace.walletScrollOffset = target
                                                workspace.walletFocus = nil
                                            } else if let offset = initialWalletOffset {
                                                walletScroll.scrollTo(y: offset)
                                            } else {
                                                // Keep the resting position at the pocket as the keyboard inset settles.
                                                walletScroll.scrollTo(edge: .bottom)
                                            }
                                        }
                                    }
                                }
                                .padding(.top, stackTop(in: geometry))
                                // Even at the last scroll position, the paper stays inside the pocket.
                                Color.clear.frame(height: max(0, walletHeight + 20 - tuckedDepth)).id("walletEnd")
                            }
                            #if DEBUG
                            if records.isEmpty { WorkflowTestControls(workspace: workspace) }
                            #endif
                        }.padding(.horizontal, 20).padding(.top, records.isEmpty ? 14 : 0).padding(.bottom, records.isEmpty ? 48 : 0)
                            .onGeometryChange(for: CGFloat.self) { content in
                                // Measure the actual stack end, including native rubber-banding.
                                // For a short stack, its resting end is above the viewport bottom.
                                let restingEnd = min(viewportHeight, content.size.height)
                                return max(0, restingEnd - content.frame(in: .named("walletScene")).maxY)
                            } action: { pull in
                                endBounce = reduceMotion ? 0 : pull
                            }
                        .opacity(presented == nil ? 1 : 0)
                        .overlay(alignment: .topLeading) {
                            if presented != nil {
                                // Compensate for the changing import/detail bar heights in the
                                // same layout pass, without waiting for scroll callbacks.
                                GeometryReader { content in
                                    let frame = content.frame(in: .global)
                                    frozenStack(inFront: false, shift: CGSize(
                                        width: walletSceneOrigin.x - frame.minX,
                                        height: walletSceneOrigin.y - frame.minY), artwork: artwork)
                                }
                            }
                        }
                    }
                    .swipeActionsContainer()
                    .onChange(of: jumpToNewest) { _, _ in
                        withAnimation(motion) { proxy.scrollTo("walletEnd", anchor: .bottom) }
                    }
                    .onChange(of: workspace.searching) { _, searching in
                        guard adjacent == nil else { return }
                        if searching {
                            saveWalletPosition(in: geometry)
                            searchPosition = WalletSearchPosition(offset: scrollOffset, receiptIDs: layout.receiptIDs)
                        } else if let position = searchPosition {
                            searchPosition = nil
                            guard layout.receiptIDs == position.receiptIDs, presented == nil,
                                  abs(scrollOffset - position.offset) > 1 else { return }
                            // UIKit can relayout the covered scroll view while the search keyboard changes its inset.
                            var transaction = Transaction(animation: nil)
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                walletScroll.scrollTo(y: max(0, position.offset))
                            }
                        }
                    }
                    .onChange(of: workspace.walletFocus) { _, focus in
                        guard adjacent == nil, let focus, presented == nil, positioned, layout.indexByID[focus.receiptID] != nil else { return }
                        let calibration = (stackSceneY ?? stackTop(in: geometry)) + scrollOffset - stackTop(in: geometry)
                        let target = focusOffset(focus, geometry: geometry, calibration: calibration)
                        var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            walletScroll.scrollTo(y: target); workspace.walletScrollOffset = target
                            workspace.walletFocus = nil
                        }
                    }
                    .onChange(of: workspace.walletJumpID) { _, id in
                        guard adjacent == nil, let id, let section = layout.sections.first(where: { $0.id == id }) else { return }
                        revealedID = nil
                        let curve = projection(in: geometry)
                        let readingPosition = elastic ? curve.logicalReadingY : curve.readingY
                        let target = max(0, stackTop(in: geometry) + offset(section.indices.lowerBound) - readingPosition)
                        withAnimation(motion) { walletScroll.scrollTo(y: target) }
                        workspace.walletJumpID = nil
                    }
                    // Keep the native toolbar blur active over the frozen back stack.
                    .modifier(WalletRetreat(progress: expanded ? 1 : 0, distance: 0))
                    .scrollDisabled(presented != nil)
                    .allowsHitTesting(presented == nil)
                    .accessibilityHidden(true, isEnabled: presented != nil || adjacent != nil)
                    .scrollBounceBehavior(.always)
                    .scrollPosition($walletScroll)
                    .onScrollPhaseChange { _, phase, context in
                        walletScrollPhase = phase
                        if phase == .idle && !workspace.searching {
                            let offset = context.geometry.contentOffset.y + context.geometry.contentInsets.top
                            saveWalletPosition(in: geometry, at: offset)
                        }
                    }
                    .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
                        scrollOffset = offset
                        if let page, positioned, presented == nil, !workspace.searching, walletScrollPhase != .idle {
                            workspace.saveWalletOffset(offset, for: page.scope)
                        }
                        #if DEBUG
                        if positioned && presented == nil && walletScrollPhase != .idle {
                            syntheticWalletPocket?.trackOffset(max(0, offset))
                        }
                        #endif
                    }
                    .walletScreenEdges(in: geometry)
                    // Draw paper into the pocket, but only start receipt gestures above its lip.
                    .contentShape(.interaction, PaperViewport(bottom: showsPocket ? pocketTop : emptyCut,
                                                              topInset: geometry.safeAreaInsets.top))
                    .clipShape(PaperViewport(bottom: records.isEmpty ? emptyCut : pocketCut,
                                             topInset: geometry.safeAreaInsets.top))
                }
                if showsPocket {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        walletPocket(in: geometry) { jumpToNewest += 1 }
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("walletScene")) } action: {
                                walletHeight = $0.height
                                if adjacent == nil { paging?.pocketHeight = $0.height }
                                if presented == nil { walletFrame = $0 }
                            }
                            .padding(.horizontal, 20).padding(.bottom, 20)
                    }
                    .frame(width: max(0, geometry.size.width), height: max(0, geometry.size.height))
                    .offset(y: pocketMotion)
                    .opacity(presented == nil ? 1 : 0)
                    .allowsHitTesting(presented == nil)
                    .accessibilityHidden(true, isEnabled: presented != nil || adjacent != nil)
                    .zIndex(Double(records.count + 2))
                }
                if let presented {
                    let pocketY = walletFrame.minY + walletShift.height
                    let retreat = WalletRetreat(progress: expanded ? 1 : 0, distance: reduceMotion ? 0 : 38)
                    let movingCut = walletFrame == .zero ? screenBottom : pocketY + walletFrame.height / 2 + (expanded ? walletTravel : 0)
                    liftedPaper(presented, origin: origin.offsetBy(dx: walletShift.width, dy: walletShift.height))
                        .frame(width: max(0, geometry.size.width), height: max(0, geometry.size.height))
                        .clipShape(PaperViewport(bottom: reduceMotion ? screenBottom : movingCut,
                                                 topInset: geometry.safeAreaInsets.top))
                        .zIndex(Double(selectedLayer))
                    if selectedLayer > 0 {
                        transitionHeading(at: selectedLayer - 1)
                            .frame(width: origin.frame.width, alignment: .leading)
                            .offset(x: origin.frame.minX + walletShift.width,
                                    y: origin.frame.minY + walletShift.height)
                            .modifier(WalletRetreat(progress: expanded ? 1 : 0,
                                distance: reduceMotion ? 0 : -max(0, origin.frame.minY) * 0.54))
                            .zIndex(Double(selectedLayer) - 0.5)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    // Papers covering the selection must stay above it until they recede.
                    frozenStack(inFront: true, shift: walletShift, artwork: artwork)
                    .frame(width: geometry.size.width, height: viewportHeight, alignment: .topLeading)
                    .clipShape(PaperViewport(bottom: pocketY + walletFrame.height / 2,
                                             topInset: geometry.safeAreaInsets.top))
                    .compositingGroup()
                    .modifier(retreat)
                    .zIndex(Double(selectedLayer + 1))
                    .allowsHitTesting(false).accessibilityHidden(true)
                    if walletFrame != .zero {
                        let pocketX = walletFrame.minX + walletShift.width
                        walletBack(in: geometry)
                            .offset(x: pocketX, y: pocketY - 12)
                            .modifier(retreat)
                            .zIndex(-1)
                            .allowsHitTesting(false).accessibilityHidden(true)
                        walletPocket(in: geometry) {}
                            .frame(width: walletFrame.width, height: walletFrame.height)
                            .offset(x: pocketX, y: pocketY)
                            .modifier(retreat)
                            .zIndex(Double(records.count + 2))
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .coordinateSpace(name: "walletScene")
            .onAppear {
                guard adjacent == nil, page?.scope == workspace.walletScope else { return }
                rising = launchCandidate
                workspace.firstWalletPresentation = false
            }
            .task(id: rising && positioned && stackSceneY != nil) {
                guard rising, positioned, stackSceneY != nil else { return }
                // Let the initial scroll-to-anchor transaction finish without a timer.
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(.timingCurve(0.16, 0.78, 0.25, 1, duration: 0.46)) { rising = false }
            }
            .onChange(of: records.isEmpty || reduceMotion || directLaunch || presented != nil) { _, skip in
                if skip { rising = false }
            }
            .task(id: artworkStyle) {
                guard artworkStyle != paperArtwork?.style, !Task.isCancelled else { return }
                paperArtwork = artworkStyle.flatMap(WalletPaperArtwork.init(style:))
            }
            .sensoryFeedback(trigger: sectionFeedback) { _, _ in
                hapticFeedbackEnabled && scenePhase == .active ? .selection : nil
            }
            .animation(motion, value: layout.receiptIDs)
            .onChange(of: layout.receiptIDs) { _, ids in
                if ids.isEmpty && presented == nil {
                    positioned = false; stackSceneY = nil; scrollOffset = 0; openingOffset = 0
                }
            }
            .onDisappear {
                #if DEBUG
                if syntheticWalletPocket != nil { return }
                #endif
                if !workspace.searching { saveWalletPosition(in: geometry) }
            }
            .onChange(of: workspace.selected) { _, current in
                guard let current, presented?.id == current.id else { return }
                presented = current
                if let index = retainedRecords?.firstIndex(where: { $0.id == current.id }) { retainedRecords?[index] = current }
            }
            .onChange(of: selectedID, initial: true) { _, next in
                revealedID = nil
                if next != nil, let record = workspace.selected {
                    if presented?.id != record.id { preparePresentation(record, geometry: geometry) }
                } else if presented != nil {
                    let returningID = presented?.id
                    prepareUpdatedReturn(in: geometry)
                    var restoration = Transaction(animation: nil)
                    restoration.disablesAnimations = true
                    withTransaction(restoration) {
                        walletScroll.scrollTo(y: openingOffset)
                        readerSettled = false
                    }
                    withAnimation(paperMotion, completionCriteria: .removed) { expanded = false } completion: {
                        guard selectedID == nil, presented?.id == returningID else { return }
                        var transaction = Transaction(animation: nil)
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            presented = nil; departingPapers = []; retainedRecords = nil; retainedLayout = nil
                            if workspace.walletReceipts.isEmpty {
                                positioned = false; stackSceneY = nil; scrollOffset = 0; openingOffset = 0
                            }
                        }
                    }
                }
            }

        }
    }
    private var initialWalletOffset: CGFloat? {
        #if DEBUG
        if let syntheticWalletPocket { return syntheticWalletPocket.initialOffset }
        #endif
        if let page { return workspace.walletOffset(for: page.scope) }
        return workspace.walletScrollOffset
    }

    private var emptyWalletTitle: LocalizedStringKey {
        if workspace.hasBrowseFilters { return "No matching receipts" }
        if let page {
            switch page.scope {
            case .favorites: return "No favorites yet"
            case .collection: return "This wallet is empty"
            case .all: break
            }
        }
        return workspace.receipts.isEmpty ? "A place for your receipts" : "Your wallet is clear"
    }

    private func saveWalletPosition(in geometry: GeometryProxy, at finalOffset: CGFloat? = nil) {
        guard positioned, presented == nil, workspace.active, !workspace.openedFromSavedDraftShortcut, !records.isEmpty else { return }
        let position = finalOffset ?? scrollOffset
        if let page {
            guard page.scope == workspace.walletScope else { return }
            workspace.saveWalletOffset(position, for: page.scope)
        }
        #if DEBUG
        syntheticWalletPocket?.trackOffset(max(0, position))
        #endif
        let curve = projection(in: geometry)
        // Scroll phase can report the settled offset just before the geometry callback.
        let baseY = (stackSceneY ?? stackTop(in: geometry)) + scrollOffset - position
        let reading = (elastic ? curve.logicalReadingY : curve.readingY) - baseY
        let index = min(records.count - 1, elastic ? layout.lowerBound(reading) : plainLayout.lowerBound(reading))
        let y = baseY + offset(index)
        let drift = reduceMotion ? 0 : -22 * tanh(position / 400) - endBounce * 0.22
        workspace.walletScrollOffset = position
        workspace.walletAnchorID = layout.receiptIDs[index]
        workspace.walletAnchorY = (elastic ? curve.displayedPosition(y, endPull: endBounce) : y) + drift
    }

    private func preview(for record: ReceiptRecord) -> ReceiptWalletPreview {
        if let preview = workspace.walletPreviews[record.id], preview.matches(record) { return preview }
        return ReceiptWalletPreview(record: record)
    }

    private func preparePresentation(_ record: ReceiptRecord, geometry: GeometryProxy,
                                     tappedPose: ReceiptWalletPaperPose? = nil) {
        openingOffset = scrollOffset
        workspace.walletScrollOffset = openingOffset
        // Keep the transition at the same screen position while native bars change the scene's insets.
        walletSceneOrigin = geometry.frame(in: .global).origin
        let snapshot = records
        let curve = projection(in: geometry)
        let baseY = stackSceneY ?? stackTop(in: geometry)
        let poses = visiblePaperPoses(in: geometry, curve: curve, baseY: baseY, endPull: endBounce, drift: pocketMotion)
        let index = layout.indexByID[record.id]
        let selectedPose = tappedPose ?? poses.first(where: { $0.index == index })?.pose
            ?? ReceiptWalletPaperPose(
                frame: CGRect(origin: CGPoint(x: 30, y: 52), size: paperSize(in: geometry)),
                scale: 1, tilt: index.map { elastic ? tilt($0) : 0 } ?? 0)
        retainedRecords = snapshot
        retainedLayout = layout
        selectedLayer = (index ?? snapshot.count) + 1
        origin = selectedPose
        workspace.walletAnchorID = record.id
        workspace.walletAnchorY = selectedPose.frame.minY
        departingPapers = departingPapers(in: geometry, poses: poses, excluding: record.id, selected: selectedPose)
        walletFrame = CGRect(x: 20, y: geometry.size.height - walletHeight - 20 + pocketMotion,
                             width: max(0, geometry.size.width - 40), height: walletHeight)
        walletTravel = geometry.size.height + geometry.safeAreaInsets.bottom + 60 - walletFrame.minY
        // All siblings mount at their home positions before the next display frame.
        expanded = false
        readerSettled = false
        presented = record
    }
    private func focusOffset(_ focus: ReceiptWalletFocus, geometry: GeometryProxy, calibration: CGFloat) -> CGFloat {
        guard let index = layout.indexByID[focus.receiptID] else { return max(0, scrollOffset) }
        let curve = projection(in: geometry), desiredY = focus.y ?? curve.readingY
        let top = stackTop(in: geometry)
        let maximum = max(0, top + contentHeight + walletHeight + 20 - tuckedDepth - geometry.size.height)
        var target = scrollOffset
        // The leather follows normal scrolling by a small bounded amount.
        for _ in 0..<4 {
            let drift = reduceMotion ? 0 : -22 * tanh(target / 400)
            let logical = elastic ? curve.logicalPosition(desiredY - drift) : desiredY - drift
            target = min(maximum, max(0, top + offset(index) + calibration - logical))
        }
        return target
    }
    private func prepareUpdatedReturn(in geometry: GeometryProxy) {
        guard let focus = workspace.walletFocus, !workspace.walletReceipts.isEmpty else { return }
        let calibration = (stackSceneY ?? stackTop(in: geometry)) + openingOffset - stackTop(in: geometry)
        // All departing copies remain invisible while the fresh home layout is prepared.
        retainedRecords = workspace.walletReceipts; retainedLayout = workspace.walletLayout
        walletSceneOrigin = geometry.frame(in: .global).origin
        guard layout.indexByID[focus.receiptID] != nil else { workspace.walletFocus = nil; return }
        openingOffset = focusOffset(focus, geometry: geometry, calibration: calibration)
        workspace.walletScrollOffset = openingOffset
        let base = stackTop(in: geometry) - openingOffset + calibration
        let curve = projection(in: geometry)
        let drift = reduceMotion ? 0 : -22 * tanh(openingOffset / 400)
        let poses = visiblePaperPoses(in: geometry, curve: curve, baseY: base, endPull: 0, drift: drift)
        if let id = presented?.id, let index = layout.indexByID[id],
           let pose = poses.first(where: { $0.index == index })?.pose {
            origin = pose
            selectedLayer = index + 1
        }
        departingPapers = departingPapers(in: geometry, poses: poses, excluding: presented?.id, selected: origin)
        walletFrame.origin.y = geometry.size.height - walletHeight - 20 + drift
        walletTravel = geometry.size.height + geometry.safeAreaInsets.bottom + 60 - walletFrame.minY
        workspace.walletFocus = nil
    }
    private func projection(in geometry: GeometryProxy) -> ReceiptStackProjection {
        let fullHeight = geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
        return tracking.projection(viewportHeight: geometry.size.height,
            readingY: fullHeight / 3 - geometry.safeAreaInsets.top,
            anchor: geometry.size.height - walletHeight - 20 + tuckedDepth - ReceiptWalletLayout.paperHeight)
    }
    private func paperSize(in geometry: GeometryProxy) -> CGSize {
        CGSize(width: max(0, geometry.size.width - 60), height: previewHeight)
    }

    private func visiblePaperPoses(in geometry: GeometryProxy, curve: ReceiptStackProjection,
                                  baseY: CGFloat, endPull: CGFloat, drift: CGFloat) -> [(index: Int, pose: ReceiptWalletPaperPose)] {
        let useDepth = elastic
        let size = paperSize(in: geometry)
        let topInset = geometry.safeAreaInsets.top
        let offsets = layout.offsets
        let plain = plainLayout
        return visibleIndices(curve, baseY: baseY, endPull: endPull).map { index in
            let logicalY = baseY + (useDepth ? offsets[index] : plain.offset(index))
            let y = (useDepth ? curve.displayedPosition(logicalY, endPull: endPull) : logicalY) + drift
            return (index, ReceiptWalletPaperPose(frame: CGRect(origin: CGPoint(x: 30, y: y), size: size),
                                                 scale: useDepth ? curve.paperScale(at: y, topInset: topInset, paperHeight: size.height) : 1,
                                                 tilt: useDepth ? tilt(index) : 0))
        }
    }

    private func departingPapers(in geometry: GeometryProxy, poses: [(index: Int, pose: ReceiptWalletPaperPose)],
                                 excluding selectedID: UUID?, selected: ReceiptWalletPaperPose) -> [WalletDepartingPaper] {
        poses.compactMap { index, pose in
            let record = records[index]
            let frame = pose.scaledFrame
            guard record.id != selectedID, frame.maxY > -geometry.safeAreaInsets.top - 48,
                  frame.minY < geometry.size.height + geometry.safeAreaInsets.bottom + 48 else { return nil }
            return WalletDepartingPaper(record: record, preview: preview(for: record), index: index, pose: pose,
                travel: ReceiptDepartureGeometry.travel(frame: frame, selected: selected.scaledFrame,
                    viewportHeight: geometry.size.height, topInset: geometry.safeAreaInsets.top,
                    bottomInset: geometry.safeAreaInsets.bottom))
        }
    }

    private func frozenStack(inFront: Bool, shift: CGSize, artwork: WalletPaperArtwork?) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(departingPapers) { paper in
                if (paper.index + 1 > selectedLayer) == inFront {
                    ReceiptPreviewSurface(preview: paper.preview, emphasized: paper.index == records.count - 1,
                                          artwork: artwork?.style.size == paper.pose.frame.size ? artwork : nil)
                        .equatable()
                        .frame(width: paper.pose.frame.width, height: paper.pose.frame.height)
                        .rotationEffect(.degrees(paper.pose.tilt))
                        .scaleEffect(paper.pose.scale, anchor: .top)
                        .overlay(alignment: .topLeading) { transitionHeading(at: paper.index) }
                        .offset(x: paper.pose.frame.minX + shift.width,
                                y: paper.pose.frame.minY + shift.height +
                                   (expanded && !reduceMotion ? max(-48, min(96, paper.travel * 0.15)) : 0))
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func paperStack(in geometry: GeometryProxy, artwork: WalletPaperArtwork?) -> some View {
        let snapshot = records
        let folded = rising || launchCandidate
        let lip = geometry.size.height - walletHeight - 20 + pocketMotion
        let renderLayout = layout
        let isElastic = elastic
        let header = headingHeight
        let plain = plainLayout
        let curve = projection(in: geometry)
        let baseY = stackSceneY ?? stackTop(in: geometry)
        // Capture each visible record with its pose and heading before SwiftUI
        // evaluates the deferred ForEach and overlay closures.
        let papers = visiblePaperPoses(in: geometry, curve: curve, baseY: baseY, endPull: endBounce, drift: pocketMotion).map { index, pose in
            let section = renderLayout.sections[renderLayout.sectionIndices[index]]
            return (index: index, record: snapshot[index], pose: pose,
                    section: section.indices.lowerBound == index ? section : nil)
        }
        return ZStack(alignment: .topLeading) {
            ForEach(papers, id: \.record.id) { paper in
                card(paper.record, index: paper.index, pose: paper.pose, geometry: geometry, artwork: artwork)
                    .frame(height: paper.pose.frame.height)
                    .id(paper.record.id)
                    .zIndex(revealedID == paper.record.id ? Double(snapshot.count + 1) : Double(paper.index + 1))
                    .rotationEffect(.degrees(paper.pose.tilt))
                    .scaleEffect(paper.pose.scale, anchor: .top)
                    .overlay(alignment: .topLeading) {
                        if let section = paper.section {
                            let month = ReceiptHistory.monthKey(paper.record)
                            monthHeading(section, month: month, height: header).offset(y: -header)
                        }
                    }
                    // Only animate the presentation offset. Scrolling and the pocket stay live.
                    .offset(y: folded ? max(0, lip + header + 6 - paper.pose.frame.minY) : 0)
                    .offset(y: paper.pose.frame.minY - baseY)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: isElastic ? renderLayout.height : plain.height, alignment: .topLeading)
        .onGeometryChange(for: WalletStackOrigin.self) {
            WalletStackOrigin(revision: renderLayout.revision, y: $0.frame(in: .named("walletScene")).minY)
        } action: { measurement in
            guard layout.revision == measurement.revision else { return }
            let value = measurement.y
            stackSceneY = value
            updateSectionFeedback(layout: renderLayout, curve: curve, baseY: value,
                                  elastic: isElastic, plain: plain, headingHeight: header)
            // Initial placement and geometry changes at rest have no phase transition.
            if walletScrollPhase == .idle && !workspace.searching { saveWalletPosition(in: geometry) }
        }
        .padding(.horizontal, 10)
    }
    private func updateSectionFeedback(layout: ReceiptWalletLayout, curve: ReceiptStackProjection,
                                       baseY: CGFloat, elastic: Bool, plain: ReceiptWalletPlainLayout,
                                       headingHeight: CGFloat) {
        let userScrolling = (walletScrollPhase == .interacting || walletScrollPhase == .decelerating)
            && positioned && presented == nil && workspace.flow == .wallet
            && workspace.active && !workspace.privacyCovered && !workspace.searching && !workspace.openedFromSavedDraftShortcut
        let headingCenterShift = pocketMotion - headingHeight / 2
        let feedbackY = elastic ? curve.sectionFeedbackY(headingCenterShift: headingCenterShift, endPull: endBounce)
            : curve.readingY
        let crossed = tracking.sectionCursor.update(in: layout, readingY: feedbackY, userScrolling: userScrolling) { section in
            let index = section.indices.lowerBound
            let logicalY = baseY + (elastic ? layout.offsets[index] : plain.offset(index))
            let paperY = elastic ? curve.displayedPosition(logicalY, endPull: endBounce) : logicalY
            return paperY + headingCenterShift
        }
        guard crossed, hapticFeedbackEnabled, scenePhase == .active else { return }
        let now = ContinuousClock.now
        if let last = tracking.lastSectionFeedback, last.duration(to: now) < .milliseconds(110) { return }
        tracking.lastSectionFeedback = now
        sectionFeedback &+= 1
    }
    private func visibleIndices(_ curve: ReceiptStackProjection, baseY: CGFloat, endPull: CGFloat) -> Range<Int> {
        if elastic {
            let bounds = tracking.paperBounds(for: curve, endPull: endPull)
            return layout.visibleIndices(lower: bounds.lowerBound - baseY, upper: bounds.upperBound - baseY)
        }
        return plainLayout.visibleIndices(lower: -80 - baseY, upper: curve.viewportHeight + 80 - baseY)
    }
    @ViewBuilder private func transitionHeading(at index: Int) -> some View {
        if layout.sectionIndices.indices.contains(index) {
            let section = layout.sections[layout.sectionIndices[index]]
            if section.indices.lowerBound == index {
                monthHeading(section, month: nil, height: headingHeight)
                    .offset(y: -headingHeight)
            }
        }
    }

    private func monthHeading(_ section: ReceiptWalletLayout.Section, month: String?, height: CGFloat) -> some View {
        let solid = ReceiptAccessibility.reduceTransparency(systemOpaque)
            || ReceiptAccessibility.contrast(systemContrast) == .increased
        let label = HStack(spacing: 6) {
            Text(section.title).fontWeight(.semibold)
            Text("· \(section.count)").foregroundStyle(.secondary).accessibilityHidden(true)
            Image(systemName: "chart.bar").accessibilityHidden(true)
        }
        .font(.caption)
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 12)
        .frame(height: height - 10)

        return Button { openOverview(month) } label: {
            Group {
                if solid {
                    label.background(Color(uiColor: .secondarySystemGroupedBackground), in: .capsule)
                        .overlay { Capsule().strokeBorder(.primary.opacity(0.35)) }
                } else {
                    label.glassEffect(.regular.interactive(), in: .capsule)
                }
            }
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(month == nil ? "Shows receipts awaiting a purchase date" : "Opens the purchase overview for this month")
        .accessibilityValue(section.count == 1 ? "1 receipt" : "\(section.count) receipts")
        .accessibilityAddTraits(.isHeader)
        .accessibilityHidden(adjacent != nil)
        .accessibilityIdentifier("walletSection-" + section.id, isEnabled: adjacent == nil)
        .padding(.leading, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func card(_ record: ReceiptRecord, index: Int, pose: ReceiptWalletPaperPose, geometry: GeometryProxy,
                      artwork: WalletPaperArtwork?) -> some View {
        ReceiptSwipePaper(record: record, preview: preview(for: record), interactive: adjacent == nil, identifier: "receipt-\(index)",
                         emphasized: index == records.count - 1, artwork: artwork) {
            guard workspace.walletLayout.indexByID[record.id] != nil else { return }
            // Freeze the screen rectangle before navigation changes native insets.
            preparePresentation(record, geometry: geometry, tappedPose: pose)
            workspace.open(record)
        } perform: { action in
            saveWalletPosition(in: geometry)
            if action == .delete { requestDelete(record) } else { workspace.organize(record, action: action) }
        } onPresentationChanged: { isPresented in
            if isPresented { revealedID = record.id }
            else if revealedID == record.id { revealedID = nil }
        }
        .allowsHitTesting(presented == nil)
    }
    private func stackTop(in geometry: GeometryProxy) -> CGFloat {
        if elastic {
            let curve = projection(in: geometry)
            return max(curve.logicalPosition(14), curve.anchor - layout.lastOffset)
        }
        let pocketTop = geometry.size.height - walletHeight - 20
        return max(14, pocketTop + tuckedDepth - contentHeight)
    }
    private func tilt(_ index: Int) -> Double {
        typeSize.isAccessibilitySize ? 0 : [-0.32, 0.40, -0.24, 0.34][index % 4]
    }
    @ViewBuilder
    private func walletPocket(in geometry: GeometryProxy, _ jump: @escaping () -> Void) -> some View {
        #if DEBUG
        if let syntheticWalletPocket {
            syntheticWalletPocket.render(records.count)
        } else {
            standardWalletPocket(in: geometry, jump)
        }
        #else
        standardWalletPocket(in: geometry, jump)
        #endif
    }

    @ViewBuilder
    private func standardWalletPocket(in geometry: GeometryProxy, _ jump: @escaping () -> Void) -> some View {
        let crown = WalletCrown(count: records.count, interactive: adjacent == nil, title: page?.scope == .all ? "Sliplet" : page?.title ?? "Sliplet",
                               filtered: workspace.hasBrowseFilters,
                    showOverview: {
                        saveWalletPosition(in: geometry)
                        openOverview(records.last.flatMap(ReceiptHistory.monthKey))
                    }, openShoppingList: openShoppingList, jumpToLatest: jump)
            .fixedSize(horizontal: false, vertical: true)
            .allowsHitTesting(presented == nil)
        if let paging {
            crown
                .contentShape(.rect)
                .gesture(paging.gesture(workspace: workspace, reduceMotion: reduceMotion))
        } else {
            crown
        }
    }
    private func walletBack(in geometry: GeometryProxy) -> some View {
        WalletBackPanel().frame(width: max(0, geometry.size.width - 40), height: walletHeight + 12)
            .accessibilityRepresentation { EmptyView() }
    }
    private func liftedPaper(_ record: ReceiptRecord, origin: ReceiptWalletPaperPose) -> some View {
        let current = workspace.selected?.id == record.id ? workspace.selected! : record
        let emphasized = layout.indexByID[record.id] == records.count - 1
        return WalletReadingScene(record: current, preview: preview(for: current), emphasized: emphasized, input: workspace.readerInput, contentReady: workspace.readerRevisionID == current.current.id || workspace.errorMessage != nil, expanded: expanded, settled: readerSettled, origin: origin,
                           reduceMotion: reduceMotion,
                           error: workspace.errorMessage,
                           loading: selectedID != nil && workspace.image == nil && workspace.errorMessage == nil,
                           showingReader: selectedID != nil && workspace.flow == .detail,
                           editLine: { workspace.openDetailLine($0) }, editNote: editNote, editTags: editTags) {
            guard selectedID == record.id, presented?.id == record.id, !expanded else { return }
            // Keep the existing paper and its return pose. Ease into place after a commit.
            let savingPaper = !reduceMotion && workspace.saveConfirmationID == current.current.id
            let opening = savingPaper ? Animation.timingCurve(0.22, 0.72, 0.28, 1, duration: 0.36) : paperMotion
            withAnimation(opening, completionCriteria: .removed) { expanded = true } completion: {
                if expanded && selectedID == record.id { readerSettled = true }
            }
        }.id(record.id)
    }
}

@MainActor private final class WalletReaderPosition {
    // Keep continuous scrolling out of the transition view's invalidation path.
    var paperFrame: CGRect?
}

/// Both paper states live inside the same native scroll edge effects.
/// The overlay never contributes to the scroll extent.
private struct WalletReadingScene: View {
    let record: ReceiptRecord
    let preview: ReceiptWalletPreview
    let emphasized: Bool
    let expanded: Bool
    let origin: ReceiptWalletPaperPose
    let reduceMotion: Bool
    let error: String?
    let loading: Bool
    let showingReader: Bool
    let editLine: ((UUID) -> Void)?
    let editNote: () -> Void
    let editTags: () -> Void
    var onReady: () -> Void
    private let reviewInput: ReceiptReviewDraft?
    private let contentReady: Bool
    private let taxedMarkers: Set<String>
    @State private var retainedInput: ReceiptReviewDraft?
    @State private var openingFrame: CGRect?
    @State private var readerPosition = WalletReaderPosition()
    let settled: Bool
    init(record: ReceiptRecord, preview: ReceiptWalletPreview, emphasized: Bool, input: ReceiptReviewDraft?, contentReady: Bool, expanded: Bool, settled: Bool, origin: ReceiptWalletPaperPose,
         reduceMotion: Bool, error: String?, loading: Bool, showingReader: Bool,
         editLine: ((UUID) -> Void)?, editNote: @escaping () -> Void, editTags: @escaping () -> Void, onReady: @escaping () -> Void) {
        self.record = record; self.preview = preview; self.emphasized = emphasized; self.expanded = expanded; self.settled = settled; self.origin = origin
        self.reduceMotion = reduceMotion; self.error = error; self.loading = loading
        self.showingReader = showingReader
        self.onReady = onReady
        self.editLine = editLine; self.editNote = editNote; self.editTags = editTags
        reviewInput = input; self.contentReady = contentReady
        taxedMarkers = record.original.paperTaxedMarkers
    }
    private var ready: Bool { showingReader && contentReady && openingFrame != nil }

    var body: some View {
        GeometryReader { geometry in
            let scene = geometry.frame(in: .global)
            let screenFrame = showingReader ? openingFrame : readerPosition.paperFrame
            let destination = screenFrame?.offsetBy(dx: -scene.minX, dy: -scene.minY) ?? origin.frame
            ZStack(alignment: .topLeading) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            if !preview.isComplete { Label("Needs review", systemImage: "exclamationmark.circle") }
                            Spacer()
                            if record.isStarred { Image(systemName: "star.fill").accessibilityLabel("Starred") }
                        }.font(.footnote.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 34).padding(.top, 10)
                            .opacity(expanded ? 1 : 0)
                        ReceiptPaper(fields: record.current.fields, input: reviewInput ?? retainedInput,
                                     reviewed: preview.isComplete, taxedMarkers: taxedMarkers, editLine: editLine)
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                                // Retain the last visible reader bounds, including its actual scroll position.
                                // Replacing the reader toolbar or reserving the import bar must not alter it.
                                guard showingReader && !frame.isEmpty else { return }
                                readerPosition.paperFrame = frame
                                if !settled { openingFrame = frame }
                            }
                            .opacity(settled ? 1 : 0)
                            .overlay(alignment: .topLeading) {
                                WalletMorphingPaper(reviewInput: reviewInput ?? retainedInput, record: record,
                                    preview: preview, emphasized: emphasized, taxedMarkers: taxedMarkers,
                                    settled: settled, progress: expanded ? 1 : 0,
                                    origin: origin, destination: destination,
                                    viewport: CGRect(x: 0, y: -geometry.safeAreaInsets.top,
                                        width: geometry.size.width,
                                        height: geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom),
                                    reduceMotion: reduceMotion)
                                    .allowsHitTesting(false).accessibilityHidden(true)
                            }
                            .padding(.horizontal, 30).padding(.top, 12)
                            .accessibilityHidden(!settled || !showingReader)
                        VStack(alignment: .leading, spacing: 18) {
                            if !record.tags.isEmpty { ReceiptTagSummary(tags: record.tags, edit: editTags) }
                            if let note = record.note { ReceiptNoteSummary(text: note, edit: editNote) }
                            if loading { ProgressView("Loading original").font(.footnote) }
                            if let error { Text(error).font(.subheadline) }
                            if record.current.fields.currency == nil { Text("Currency needs confirmation. Edit to check the saved amounts.").font(.footnote) }
                        }.padding(.horizontal, 30).fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 22).opacity(expanded ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollClipDisabled().scrollEdgeEffectStyle(.soft, for: .vertical)
                .contentMargins(.bottom, 12, for: .scrollContent)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .scrollDisabled(!settled)
                .allowsHitTesting(expanded)
                .accessibilityIdentifier("detailScreen")

            }
            .onChange(of: reviewInput, initial: true) { _, value in
                if contentReady { retainedInput = value }
            }
            .onChange(of: ready, initial: true) { _, measured in
                if measured { onReady() }
            }
        }
    }
}

/// One animatable value drives the whole silhouette. Both content layouts are measured
/// at their final widths, rather than rebuilding receipt rows during every animation frame.
private struct WalletMorphingPaper: View, Animatable {
    let reviewInput: ReceiptReviewDraft?
    let record: ReceiptRecord
    let preview: ReceiptWalletPreview
    let emphasized: Bool
    let taxedMarkers: Set<String>
    let settled: Bool
    var progress: CGFloat
    let origin: ReceiptWalletPaperPose
    let destination: CGRect
    let viewport: CGRect
    let reduceMotion: Bool
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    private func blend(_ start: CGFloat, _ end: CGFloat) -> CGFloat { start + (end - start) * progress }

    @Environment(\.receiptPaperAppearance) private var paperAppearance
    @Environment(\.colorScheme) private var scheme

    // Exchange the two layouts across a narrow band of paper. Crossfading all of
    // the ink at once superimposes unrelated prices and merchant baselines.
    @ViewBuilder private var previewMask: some View {
        if reduceMotion {
            Color.black.opacity(1 - progress)
        } else {
            let edge = min(1, max(0, (progress - 0.18) / 0.41)) * 1.08
            LinearGradient(colors: [.clear, .black],
                           startPoint: UnitPoint(x: 0.5, y: edge - 0.08),
                           endPoint: UnitPoint(x: 0.5, y: edge))
        }
    }

    var body: some View {
        if !settled { transitionPaper }
    }
    private var transitionPaper: some View {
        // Collapse the visible slice, never rewind hundreds of offscreen rows.
        // Leave enough overscan to keep the torn edge and its shadow outside the screen.
        let bounds = viewport.insetBy(dx: 0, dy: -36)
        let top = min(max(destination.minY, bounds.minY), destination.maxY)
        let bottom = max(top, min(destination.maxY, bounds.maxY))
        let slice = CGRect(x: destination.minX, y: top, width: destination.width, height: bottom - top)
        let start = reduceMotion ? slice : origin.frame
        let width = max(0, blend(start.width, slice.width))
        let height = max(0, blend(start.height, slice.height))
        let depthScale = reduceMotion ? 1 : blend(origin.scale, 1)
        return ZStack(alignment: .topLeading) {
            WalletReadingContent(fields: record.current.fields, input: reviewInput, reviewed: preview.isComplete, taxedMarkers: taxedMarkers).equatable()
                .frame(width: destination.width).fixedSize(horizontal: false, vertical: true)
                .scaleEffect(destination.width > 0 ? width / destination.width : 1, anchor: .topLeading)
                .offset(y: destination.minY - top)
            ReceiptPreviewPaper(preview: preview, emphasized: emphasized).equatable()
                .frame(width: origin.frame.width, height: origin.frame.height, alignment: .topLeading)
                .scaleEffect(origin.frame.width > 0 ? width / origin.frame.width : 1, anchor: .topLeading)
                .frame(width: width, height: height, alignment: .topLeading)
                .background(paperAppearance.paperColor(in: scheme))
                .mask { previewMask }
                .accessibilityHidden(true)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .clipShape(ReceiptPaperEdge())
        .background { ReceiptPaperBackground() }
        .receiptPaperStyle()
        .rotationEffect(.degrees(reduceMotion ? 0 : origin.tilt * Double(1 - progress)))
        .scaleEffect(depthScale, anchor: .top)
        .offset(x: blend(start.minX, slice.minX) - destination.minX,
                y: blend(start.minY, slice.minY) - destination.minY)
    }
}

/// Geometry-only updates do not reformat every purchase row. Environment-driven
/// changes still update the underlying native receipt view.
private struct WalletReadingContent: View, Equatable {
    let fields: ReceiptFields
    let input: ReceiptReviewDraft?
    let reviewed: Bool
    let taxedMarkers: Set<String>
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.fields == rhs.fields && lhs.input == rhs.input && lhs.reviewed == rhs.reviewed && lhs.taxedMarkers == rhs.taxedMarkers
    }
    var body: some View {
        ReceiptPaper(fields: fields, input: input, showsSurface: false, reviewed: reviewed, taxedMarkers: taxedMarkers)
    }
}

private struct WalletCrown: View {
    let count: Int
    let interactive: Bool
    var title = "Sliplet"
    var filtered = false
    var showOverview: () -> Void
    var openShoppingList: () -> Void
    var jumpToLatest: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.receiptWalletColor) private var walletColor
    @Environment(\.colorScheme) private var scheme

    private var palette: WalletLeatherPalette { walletColor.leatherPalette(in: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(.title2, design: .serif, weight: .semibold)).lineLimit(1)
                        .shadow(color: palette.stampShadow, radius: 0, y: -0.65)
                        .accessibilityHidden(!interactive).accessibilityIdentifier("walletHeading", isEnabled: interactive)
                    savedCount
                }
                Spacer(minLength: 6)
                if !typeSize.isAccessibilitySize {
                    Button("Shopping List", systemImage: "checklist", action: openShoppingList)
                        .labelStyle(.iconOnly)
                        .buttonStyle(ReceiptSecondaryStyle(circular: true))
                        .environment(\.colorScheme, walletColor.controlScheme(in: scheme))
                        .accessibilityHidden(!interactive).accessibilityIdentifier("openShoppingList", isEnabled: interactive)
                }
                Button("Purchase overview", systemImage: "chart.bar", action: showOverview)
                    .labelStyle(.iconOnly)
                    .font(typeSize.isAccessibilitySize ? .system(size: 21, weight: .medium) : nil)
                    .buttonStyle(ReceiptSecondaryStyle(circular: true, diameter: typeSize.isAccessibilitySize ? 48 : 44))
                    .environment(\.colorScheme, walletColor.controlScheme(in: scheme))
                    .accessibilityHidden(!interactive).accessibilityIdentifier("walletPurchaseOverview", isEnabled: interactive)
                if count > 3 {
                    Button("Jump to newest receipt", systemImage: "arrow.down", action: jumpToLatest)
                        .labelStyle(.iconOnly)
                        .font(typeSize.isAccessibilitySize ? .system(size: 21, weight: .medium) : nil)
                        .buttonStyle(ReceiptSecondaryStyle(circular: true, diameter: typeSize.isAccessibilitySize ? 48 : 44))
                        .environment(\.colorScheme, walletColor.controlScheme(in: scheme))
                        .accessibilityHidden(!interactive).accessibilityIdentifier("latestReceipt", isEnabled: interactive)
                }
            }
            if typeSize.isAccessibilitySize {
                Button(action: openShoppingList) {
                    HStack(spacing: 9) {
                        Image(systemName: "checklist")
                            .font(.system(size: 20, weight: .medium))
                            .accessibilityHidden(true)
                        Text("Shopping List")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.70)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(ReceiptSecondaryStyle())
                .environment(\.colorScheme, walletColor.controlScheme(in: scheme))
                .accessibilityHidden(!interactive).accessibilityIdentifier("openShoppingList", isEnabled: interactive)
            }
        }
        .foregroundStyle(palette.ink)
        .padding(.horizontal, 28).padding(.top, 26).padding(.bottom, 26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { LeatherWalletSurface() }
        .accessibilityElement(children: interactive ? .contain : .ignore)
        .accessibilityHidden(!interactive)
        .accessibilityIdentifier("walletPocket", isEnabled: interactive)
        .accessibilityLabel(filtered ? "\(title), \(count) matching receipts" : "\(title), \(count) saved receipts")
    }

    private var savedCount: some View {
        Text(filtered ? String(localized: "\(count) matching") : String(localized: "\(count) saved"))
            .font(.subheadline).lineLimit(1).minimumScaleFactor(0.6)
    }

}

/// A shallow scooped mouth sits in front of the inserted papers, with a separate leather welt.
private struct WalletPocketFace: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height, corner: CGFloat = min(28, h / 3)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: corner))
        p.addQuadCurve(to: CGPoint(x: corner, y: 8), control: CGPoint(x: 0, y: 8))
        p.addCurve(to: CGPoint(x: w - corner, y: 8), control1: CGPoint(x: w * 0.3, y: 18), control2: CGPoint(x: w * 0.7, y: 18))
        p.addQuadCurve(to: CGPoint(x: w, y: corner), control: CGPoint(x: w, y: 8))
        p.addLine(to: CGPoint(x: w, y: h - corner))
        p.addQuadCurve(to: CGPoint(x: w - corner, y: h), control: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: corner, y: h))
        p.addQuadCurve(to: CGPoint(x: 0, y: h - corner), control: CGPoint(x: 0, y: h))
        p.closeSubpath(); return p
    }
}

private struct WalletStitch: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 9, y: 32)); p.addLine(to: CGPoint(x: 9, y: r.height - 28))
        p.addQuadCurve(to: CGPoint(x: 28, y: r.height - 9), control: CGPoint(x: 9, y: r.height - 9))
        p.addLine(to: CGPoint(x: r.width - 28, y: r.height - 9))
        p.addQuadCurve(to: CGPoint(x: r.width - 9, y: r.height - 28), control: CGPoint(x: r.width - 9, y: r.height - 9))
        p.addLine(to: CGPoint(x: r.width - 9, y: 32)); return p
    }
}

private struct WalletLeatherPalette {
    var rim: [Color]
    var face: [Color]
    var back: [Color]
    var welt: Color
    var thread: Color
    var ink: Color
    var stampShadow: Color = .black.opacity(0.35)
}

struct WalletLeatherSample: View {
    let color: ReceiptWalletColor
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = color.leatherPalette(in: scheme)
        let patch = RoundedRectangle(cornerRadius: 13)
        let seam = RoundedRectangle(cornerRadius: 8).inset(by: 5)
        patch.fill(LinearGradient(colors: palette.face, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay { patch.fill(WalletFinish.leather) }
            .overlay { patch.strokeBorder(palette.welt.opacity(0.65), lineWidth: 1) }
            .overlay { patch.inset(by: 1).strokeBorder(.white.opacity(0.22), lineWidth: 1) }
            .overlay {
                seam.stroke(.black.opacity(0.32), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 3]))
                seam.stroke(palette.thread, style: StrokeStyle(lineWidth: 0.8, lineCap: .round, dash: [3, 3]))
                    .offset(y: -0.5)
            }
    }
}

struct WalletPaperSample: View {
    let paper: ReceiptPaperAppearance
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ReceiptPaperBackground(castsShadow: false)
            .environment(\.receiptPaperAppearance, paper)
            .environment(\.colorScheme, paper == .matchAppearance ? .light : scheme)
            .overlay {
                if paper == .matchAppearance {
                    ReceiptPaperBackground(castsShadow: false)
                        .environment(\.receiptPaperAppearance, paper)
                        .environment(\.colorScheme, .dark)
                        .mask {
                            HStack(spacing: 0) {
                                Color.clear
                                Rectangle()
                            }
                        }
                }
            }
    }
}

private extension ReceiptWalletColor {
    func controlScheme(in scheme: ColorScheme) -> ColorScheme {
        switch self {
        case .brown: scheme
        case .ivory: .light
        case .black: .dark
        }
    }

    func leatherPalette(in scheme: ColorScheme) -> WalletLeatherPalette {
        let dark = scheme == .dark
        switch self {
        case .brown:
            return WalletLeatherPalette(
                rim: dark ? [Color(red: 0.44, green: 0.29, blue: 0.18), Color(red: 0.24, green: 0.14, blue: 0.09)]
                    : [Color(red: 0.71, green: 0.51, blue: 0.33), Color(red: 0.41, green: 0.26, blue: 0.17)],
                face: dark ? [Color(red: 0.48, green: 0.296, blue: 0.182), Color(red: 0.26, green: 0.148, blue: 0.092)]
                    : [Color(red: 0.65, green: 0.419, blue: 0.26), Color(red: 0.42, green: 0.24, blue: 0.145)],
                back: dark ? [Color(red: 0.32, green: 0.19, blue: 0.12), Color(red: 0.21, green: 0.13, blue: 0.08)]
                    : [Color(red: 0.58, green: 0.38, blue: 0.24), Color(red: 0.41, green: 0.26, blue: 0.17)],
                welt: Color(red: 0.18, green: 0.09, blue: 0.05),
                thread: Color(red: 0.94, green: 0.76, blue: 0.55),
                ink: Color(red: 0.99, green: 0.94, blue: 0.85))
        case .ivory:
            return WalletLeatherPalette(
                rim: [rgb(0xF4EADB), rgb(0x8F8270)],
                face: dark ? [rgb(0xE5DCCD), rgb(0xBAAD9B)] : [rgb(0xF7F0E3), rgb(0xD6CBBA)],
                back: [rgb(0xB6AA99), rgb(0x776959)],
                welt: rgb(0x9E907D), thread: rgb(0xF7EBDD), ink: rgb(0x2B241C), stampShadow: .white.opacity(0.38))
        case .black:
            return WalletLeatherPalette(
                rim: [rgb(0x535356), rgb(0x171719)],
                face: dark ? [rgb(0x363638), rgb(0x1C1C1E)] : [rgb(0x414144), rgb(0x202022)],
                back: [rgb(0x333337), rgb(0x121214)],
                welt: rgb(0x161618), thread: rgb(0xB4B0AC), ink: rgb(0xF5F2EF))
        }
    }

    private func rgb(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 255) / 255,
              green: Double((hex >> 8) & 255) / 255,
              blue: Double(hex & 255) / 255)
    }
}

private enum WalletFinish {
    @MainActor static let leather = tile(paper: false)
    @MainActor static let fibers = tile(paper: true)

    // Draw once at native detail. Wrap marks at the tile boundaries.
    @MainActor private static func tile(paper: Bool) -> ImagePaint {
        let side: CGFloat = 96
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let bitmap = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let context = renderer.cgContext
            var seed: UInt64 = 937
            func next() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1
                return CGFloat(seed >> 40) / 16777216
            }
            let strength: CGFloat = paper ? 0.055 : 0.06
            for _ in 0..<(paper ? 4800 : 8200) {
                let x = next() * side, y = next() * side
                let light = next() > 0.5
                context.setFillColor(gray: light ? 1 : 0, alpha: strength * next())
                context.fillEllipse(in: CGRect(x: x, y: y, width: 0.35 + next() * 0.55, height: 0.5))
            }
            context.setLineCap(.round)
            for _ in 0..<(paper ? 600 : 1650) {
                let x = next() * side, y = next() * side
                let length = (0.4 + next()) * (paper ? 2.5 : 2.1)
                let angle = (next() - 0.5) * (paper ? 2.2 : 3.14)
                let depth = next() * (paper ? 0.045 : 0.072)
                for dx: CGFloat in x < 4 ? [0, side] : x > side - 4 ? [0, -side] : [0] {
                    for dy: CGFloat in y < 4 ? [0, side] : y > side - 4 ? [0, -side] : [0] {
                        context.saveGState()
                        context.translateBy(x: x + dx, y: y + dy)
                        context.rotate(by: angle)
                        context.setLineWidth(paper ? 0.28 : 0.42)
                        for edge in 0...1 {
                            context.setStrokeColor(gray: CGFloat(edge), alpha: depth)
                            context.move(to: .zero)
                            context.addQuadCurve(to: CGPoint(x: length, y: 0), control: CGPoint(x: length * 0.5, y: -length * 0.45))
                            context.strokePath()
                            context.translateBy(x: 0, y: 0.48)
                        }
                        context.restoreGState()
                    }
                }
            }
        }
        return ImagePaint(image: Image(uiImage: bitmap), scale: 1)
    }
}

struct LeatherWalletSurface: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.receiptWalletColor) private var walletColor

    var body: some View {
        let dark = scheme == .dark
        let palette = walletColor.leatherPalette(in: scheme)
        ZStack {
            // Only the front welt and face belong here. The back is a scene sibling below all papers.
            WalletPocketFace().fill(LinearGradient(colors: palette.rim, startPoint: .top, endPoint: .bottom))
                .overlay { WalletPocketFace().stroke(.white.opacity(0.16), lineWidth: 1) }
            WalletPocketFace().fill(palette.welt).padding(.horizontal, 6).padding(.top, 1).padding(.bottom, 6)
            WalletPocketFace()
                .fill(LinearGradient(colors: palette.face, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    WalletPocketFace().fill(WalletFinish.leather)
                    WalletPocketFace().fill(LinearGradient(
                        colors: [.white.opacity(0.16), .clear, .black.opacity(0.08), .black.opacity(0.23)],
                        startPoint: .top, endPoint: .bottom))
                    WalletPocketFace().stroke(.white.opacity(0.28), lineWidth: 0.6).padding(1.5)
                }
                .overlay { WalletPocketFace().stroke(.black.opacity(0.22), lineWidth: 1) }
                .overlay { WalletPocketFace().stroke(.white.opacity(0.14), lineWidth: 0.7).padding(1) }
                .overlay {
                    WalletStitch().stroke(.black.opacity(0.34),
                                          style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 3]))
                    WalletStitch().stroke(palette.thread.opacity(dark ? 0.56 : 0.75), style: StrokeStyle(lineWidth: 0.8, lineCap: .round, dash: [3, 3]))
                        .offset(y: -0.5)
                }
                .padding(.horizontal, 4).padding(.bottom, 4)
        }
        .compositingGroup()
        // Contact shadow belongs to the leather mouth, so exposed paper never fades away.
        .shadow(color: .black.opacity(dark ? 0.4 : 0.24), radius: 4, y: -2)
        .shadow(color: .black.opacity(dark ? 0.4 : 0.2), radius: 10, y: 8)
        .shadow(color: .black.opacity(0.18), radius: 2, y: 2)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct WalletBackPanel: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.receiptWalletColor) private var walletColor

    var body: some View {
        RoundedRectangle(cornerRadius: 28)
            .fill(LinearGradient(colors: walletColor.leatherPalette(in: scheme).back, startPoint: .top, endPoint: .bottom))
            .overlay { RoundedRectangle(cornerRadius: 28).stroke(.white.opacity(0.2), lineWidth: 0.8) }
            .overlay { RoundedRectangle(cornerRadius: 24).stroke(.black.opacity(0.22), lineWidth: 1).padding(4) }
    }
}

private struct ReceiptPaperAppearanceKey: EnvironmentKey {
    static let defaultValue: ReceiptPaperAppearance = .matchAppearance
}
private struct ReceiptWalletColorKey: EnvironmentKey {
    static let defaultValue: ReceiptWalletColor = .brown
}
extension EnvironmentValues {
    var receiptWalletColor: ReceiptWalletColor {
        get { self[ReceiptWalletColorKey.self] }
        set { self[ReceiptWalletColorKey.self] = newValue }
    }

    var receiptPaperAppearance: ReceiptPaperAppearance {
        get { self[ReceiptPaperAppearanceKey.self] }
        set { self[ReceiptPaperAppearanceKey.self] = newValue }
    }
}
extension ReceiptPaperAppearance {
    func paperScheme(in scheme: ColorScheme) -> ColorScheme {
        switch self {
        case .matchAppearance: scheme
        case .alwaysWhite, .warmWhite: .light
        case .charcoal: .dark
        }
    }

    func paperColor(in scheme: ColorScheme) -> Color {
        switch self {
        case .alwaysWhite: .white
        case .warmWhite: Color(red: 0.97, green: 0.925, blue: 0.84)
        case .charcoal, .matchAppearance:
            paperScheme(in: scheme) == .dark ? Color(red: 0.175, green: 0.164, blue: 0.15)
                : Color(red: 0.993, green: 0.976, blue: 0.94)
        }
    }
}
private struct ReceiptPaperStyle: ViewModifier {
    @Environment(\.receiptPaperAppearance) private var appearance
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content.environment(\.colorScheme, appearance.paperScheme(in: scheme))
    }
}
private struct ReceiptPaperSecondaryInk: ViewModifier {
    let enabled: Bool
    @Environment(\.colorSchemeContrast) private var systemContrast

    func body(content: Content) -> some View {
        let opacity = ReceiptAccessibility.contrast(systemContrast) == .increased ? 0.86 : 0.70
        content.foregroundStyle(.primary.opacity(enabled ? opacity : 1))
    }
}

extension View {
    func receiptPaperStyle() -> some View { modifier(ReceiptPaperStyle()) }
    func receiptPaperSecondaryInk(_ enabled: Bool = true) -> some View {
        modifier(ReceiptPaperSecondaryInk(enabled: enabled))
    }
}

/// Opaque receipt paper with a modest torn edge; long item text fades inside the preview.
struct ReceiptPaperEdge: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let radius: CGFloat = 12
        p.move(to: CGPoint(x: 0, y: radius))
        p.addQuadCurve(to: CGPoint(x: radius, y: 0), control: .zero)
        p.addLine(to: CGPoint(x: rect.maxX - radius, y: 0))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: radius), control: CGPoint(x: rect.maxX, y: 0))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 3))
        let steps = max(2, Int(rect.width / 18) * 2)
        for step in stride(from: steps, through: 0, by: -1) {
            p.addLine(to: CGPoint(x: rect.width * CGFloat(step) / CGFloat(steps), y: rect.maxY - (step % 2 == 0 ? 3 : 0)))
        }
        p.closeSubpath(); return p
    }
}

struct ReceiptPaperBackground: View {
    var increasedContrast: Bool? = nil
    var castsShadow = true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.receiptPaperAppearance) private var appearance

    var body: some View {
        let highlightEdge = increasedContrast ?? (ReceiptAccessibility.contrast(systemContrast) == .increased)
        let paper = ReceiptPaperEdge().fill(appearance.paperColor(in: scheme))
            .overlay {
                if !highlightEdge {
                    ReceiptPaperEdge().fill(WalletFinish.fibers)
                }
            }
            .overlay { ReceiptPaperEdge().stroke(.primary.opacity(highlightEdge ? 0.6 : 0.12), lineWidth: 0.5) }
        if castsShadow {
            paper
                .compositingGroup()
                .shadow(color: .black.opacity(scheme == .dark ? 0.60 : 0.25), radius: 8, y: 6)
                .shadow(color: .black.opacity(scheme == .dark ? 0.3 : 0.17), radius: 2, y: 2)
        } else {
            paper
        }
    }
}

/// The previews in a wallet have one size and finish. Bake just their shared paper
/// and shadows; receipt content, controls and accessibility stay as native views.
private final class WalletPaperArtwork: Sendable {
    struct Style: Equatable {
        let size: CGSize
        let scale: CGFloat
        let appearance: ReceiptPaperAppearance
        let scheme: ColorScheme
        let increasedContrast: Bool
    }

    let style: Style
    let image: UIImage

    @MainActor init?(style: Style) {
        guard style.size.width > 0, style.size.height > 0 else { return nil }
        let renderer = ImageRenderer(content:
            ReceiptPaperBackground(increasedContrast: style.increasedContrast)
                .frame(width: style.size.width, height: style.size.height)
                .padding(42)
                .environment(\.colorScheme, style.scheme)
                .environment(\.receiptPaperAppearance, style.appearance))
        renderer.scale = style.scale
        guard let image = renderer.uiImage else { return nil }
        self.style = style
        self.image = image
    }
}

private struct ReceiptSwipePaper: View {
    let record: ReceiptRecord
    let preview: ReceiptWalletPreview
    let interactive: Bool
    let identifier: String
    let emphasized: Bool
    let artwork: WalletPaperArtwork?
    var open: () -> Void
    var perform: (ReceiptWalletAction) -> Void
    var onPresentationChanged: (Bool) -> Void

    var body: some View {
        Button(action: open) {
            ReceiptPreviewSurface(preview: preview, emphasized: emphasized, artwork: artwork)
                .equatable()
                .contentShape(ReceiptPaperEdge())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preview.accessibilitySummary)
        .accessibilityHint("Opens receipt")
        .accessibilityHidden(!interactive)
        .accessibilityIdentifier(identifier, isEnabled: interactive)
        .accessibilityAction(named: Text(record.isStarred ? "Unstar" : "Star")) { perform(.star) }
        .receiptSwipeActions(record, identifier: identifier, perform: perform,
                             onPresentationChanged: onPresentationChanged)
    }
}

/// Presentation data shared by the paper, its accessibility label and the draft shortcut.
struct ReceiptWalletPreview: Equatable, Sendable {
    struct Item: Identifiable, Equatable, Sendable {
        let id: UUID
        let name: String
        let amount: String
    }

    let revisionID: UUID
    let merchant: String
    let total: String
    let date: String
    let isStarred: Bool
    let isComplete: Bool
    let items: [Item]
    let accessibilitySummary: String

    init(record: ReceiptRecord, locale: Locale = .current) {
        let fields = record.current.fields
        revisionID = record.current.id
        merchant = fields.merchant ?? String(localized: "Merchant missing")
        total = fields.total.map { "\($0.currency.code) \(ExactInput.format($0.minorUnits, scale: $0.currency.minorUnitScale))" } ?? "Total missing"
        date = PurchasePresentation.date(fields.purchaseDate, locale: locale)
        isStarred = record.isStarred
        isComplete = ReceiptCompletion.isComplete(record)
        items = fields.items.prefix(2).map {
            Item(id: $0.id, name: $0.paperName,
                 amount: $0.amount.map { ExactInput.format($0.minorUnits, scale: $0.currency.minorUnitScale) } ?? "—")
        }
        accessibilitySummary = [merchant, ExactInput.dateText(fields.purchaseDate), total,
                                isStarred ? "Starred" : "", isComplete ? "Finished" : "Needs review"]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func matches(_ record: ReceiptRecord) -> Bool {
        revisionID == record.current.id && isStarred == record.isStarred
    }
}

private struct ReceiptPreviewSurface: View, Equatable {
    let preview: ReceiptWalletPreview
    let emphasized: Bool
    let artwork: WalletPaperArtwork?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.preview == rhs.preview && lhs.emphasized == rhs.emphasized && lhs.artwork === rhs.artwork
    }

    var body: some View {
        ReceiptPreviewPaper(preview: preview, emphasized: emphasized).equatable()
            .frame(maxHeight: .infinity, alignment: .top)
            .background {
                if let artwork {
                    Image(uiImage: artwork.image)
                        .renderingMode(.original)
                        .frame(width: artwork.style.size.width, height: artwork.style.size.height)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                } else {
                    ReceiptPaperBackground()
                }
            }
            .receiptPaperStyle()
    }
}

struct ReceiptPreviewPaper: View, Equatable {
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.preview == rhs.preview && lhs.emphasized == rhs.emphasized
    }
    let preview: ReceiptWalletPreview
    let emphasized: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var merchant: some View {
        Text(preview.merchant)
            .font(emphasized ? .title3.weight(.semibold) : .subheadline.weight(.semibold))
            .lineLimit(emphasized || typeSize.isAccessibilitySize ? 2 : 1)
            .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.72 : 0.85)
    }
    private var total: some View {
        ReceiptPaperAmount(text: preview.total)
            .font(emphasized ? .subheadline.bold() : .footnote.weight(.semibold))
    }
    private var metadata: some View {
        HStack(spacing: 7) {
            Text(preview.date).lineLimit(1).minimumScaleFactor(0.7)
            if preview.isStarred { Image(systemName: "star.fill") }
            if !preview.isComplete {
                Label("Needs review", systemImage: "exclamationmark.circle")
            } else if emphasized {
                ReceiptReviewedMark()
            }
        }.font(.caption).receiptPaperSecondaryInk()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: emphasized ? 8 : 5) {
            if typeSize.isAccessibilitySize {
                merchant
                total
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    merchant
                        .frame(minWidth: 48, maxWidth: .infinity, alignment: .leading)
                    total
                }
            }
            metadata
            if !typeSize.isAccessibilitySize && !preview.items.isEmpty {
                SlipPerforation().padding(.vertical, emphasized ? 2 : 0)
                ForEach(preview.items) { item in
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.name).lineLimit(1)
                            .frame(minWidth: 48, maxWidth: .infinity, alignment: .leading)
                        ReceiptPaperAmount(text: item.amount)
                    }.font(.footnote).receiptPaperSecondaryInk()
                }
            }
        }
        .fontDesign(.monospaced)
        .accessibilityRepresentation { EmptyView() }
        .foregroundStyle(.primary)
        .padding(.horizontal, emphasized ? 20 : 18)
        .padding(.top, emphasized ? 25 : 14)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct RecentlyDeletedView: View {
    let workspace: ReceiptWorkspace
    @State private var deletion: ReceiptStore.DeletedReceipt?

    var body: some View {
        List {
            if let error = workspace.trashError {
                Section {
                    Text(error)
                    Button("Try again") { Task { await workspace.refreshTrash() } }
                }
            }
            if workspace.recentlyDeleted.isEmpty && workspace.trashError == nil {
                ContentUnavailableView("No recently deleted receipts", systemImage: "trash",
                    description: Text("Receipts you delete stay here for 30 days."))
                    .listRowBackground(Color.clear)
            } else if !workspace.recentlyDeleted.isEmpty {
                Section {
                    ForEach(workspace.recentlyDeleted) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entry.merchant ?? String(localized: "Receipt")).font(.headline)
                            Text([PurchasePresentation.date(entry.purchaseDate), entry.total.map(PurchasePresentation.price)]
                                .compactMap { $0 }.joined(separator: " · "))
                            Text("Expires \(entry.expires.formatted(date: .abbreviated, time: .shortened))")
                                .font(.subheadline).foregroundStyle(.secondary)
                            HStack {
                                Button("Restore") {
                                    Task { await workspace.changeTrash(entry, action: .restore) }
                                }.accessibilityIdentifier("restoreDeletedReceipt")
                                Spacer()
                                Button("Delete permanently", role: .destructive) { deletion = entry }
                                    .accessibilityIdentifier("eraseDeletedReceipt")
                            }
                            .buttonStyle(.borderless)
                            .frame(minHeight: 44)
                        }.padding(.vertical, 4)
                    }
                } footer: {
                    Text("Receipts stay on this device for 30 days and are excluded from new backups. Restoring keeps return dates with notifications off.")
                }
            }
        }
        .navigationTitle("Recently Deleted")
        .navigationBarTitleDisplayMode(.inline)
        .task { await workspace.refreshTrash() }
        .alert("Permanently delete this receipt?", isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { entry in
            Button("Delete permanently", role: .destructive) {
                Task { await workspace.changeTrash(entry, action: .erase) }
            }
            Button("Cancel", role: .cancel) { }
        } message: { entry in
            Text("This removes \(entry.merchant ?? String(localized: "the receipt")), its original and all edits from Sliplet. This can’t be undone. Existing backups and external copies are unchanged.")
        }
    }
}

struct ReceiptWalletSettingsView: View {
    @Bindable var workspace: ReceiptWorkspace
    @Binding var hapticFeedbackEnabled: Bool
    @State private var backupMode: ReceiptBackupMode?
    @State private var information = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("Preferences") {
                    Toggle(isOn: $hapticFeedbackEnabled) { Label("Haptic feedback", systemImage: "waveform").labelStyle(SlipSettingsLabel()) }
                        .tint(.green)
                        .accessibilityIdentifier("hapticFeedbackSetting")

                    NavigationLink {
                        ReceiptAISettingsView(connection: workspace.aiConnection, privacyCovered: workspace.privacyCovered)
                    } label: {
                        let summary = workspace.aiConnection.providerOverview
                        Label {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 8) {
                                    Text("AI recognition").fixedSize()
                                    Spacer(minLength: 0)
                                    Text(summary).foregroundStyle(.secondary).fixedSize()
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("AI recognition")
                                    Text(summary).foregroundStyle(.secondary)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                            }
                        } icon: {
                            Image(systemName: "sparkles")
                        }
                        .labelStyle(SlipSettingsLabel())
                    }.accessibilityIdentifier("aiRecognitionSettings")
                }
                Section("Privacy & data") {
                    ReceiptAppLockControls()
                    NavigationLink {
                        ReceiptBackupSettingsView(workspace: workspace, mode: $backupMode)
                    } label: {
                        Label("Encrypted backups", systemImage: "lock.doc").labelStyle(SlipSettingsLabel())
                    }.accessibilityIdentifier("backupSettings")
                    NavigationLink {
                        RecentlyDeletedView(workspace: workspace)
                    } label: {
                        HStack {
                            Label("Recently Deleted", systemImage: "trash").labelStyle(SlipSettingsLabel())
                            Spacer()
                            if workspace.trashError == nil {
                                Text(workspace.recentlyDeleted.count, format: .number).foregroundStyle(.secondary)
                            }
                        }
                    }.accessibilityIdentifier("recentlyDeleted")
                    NavigationLink {
                        ReceiptStorageView(workspace: workspace) { record in
                            dismiss()
                            workspace.open(record)
                        }
                    } label: {
                        Label("Storage", systemImage: "internaldrive").labelStyle(SlipSettingsLabel())
                    }.accessibilityIdentifier("storageSettings")
                }
                Section {
                    Button("Wallet information", systemImage: "info.circle") { information = true }
                        .labelStyle(SlipSettingsLabel())
                        .accessibilityIdentifier("walletInformationSetting")
                }
                if let notice = workspace.notice { Section { Text(notice) } }
            }
            .listSectionSpacing(18)
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .disabled(workspace.saving && !workspace.backupBusy)
        }.tint(.primary)
            .sheet(isPresented: $information) { WalletInformationView() }
            .sheet(item: $backupMode, onDismiss: { workspace.cancelBackup() }) { mode in ReceiptBackupView(workspace: workspace, mode: mode) }
            .onChange(of: workspace.active) { _, active in if !active { backupMode = nil } }
    }
}

extension View {
    func receiptSwipeActions(_ record: ReceiptRecord, identifier: String, enabled: Bool = true,
                             perform: @escaping (ReceiptWalletAction) -> Void,
                             onPresentationChanged: @escaping (Bool) -> Void = { _ in }) -> some View {
        self
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if enabled {
                    Button("Delete", systemImage: "trash") { perform(.delete) }
                        .tint(.red).accessibilityLabel("Delete").accessibilityIdentifier("swipeAction-\(identifier)")
                }
            } onPresentationChanged: { onPresentationChanged($0) }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if enabled {
                    Button(record.isArchived ? "Unarchive" : "Archive", systemImage: "archivebox") { perform(.archive) }
                        .tint(.blue).accessibilityLabel(record.isArchived ? "Unarchive" : "Archive")
                        .accessibilityIdentifier("swipeAction-\(identifier)")
                }
            } onPresentationChanged: { onPresentationChanged($0) }
    }
}

private struct EmptyWalletArtwork: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.receiptWalletColor) private var walletColor
    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .overlay(alignment: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        RoundedRectangle(cornerRadius: 2).fill(.primary.opacity(0.23)).frame(width: 52, height: 5)
                        ForEach(0..<4) { index in
                            HStack {
                                RoundedRectangle(cornerRadius: 2).fill(.primary.opacity(0.12)).frame(width: index == 2 ? 52 : 72, height: 3)
                                Spacer()
                                RoundedRectangle(cornerRadius: 2).fill(.primary.opacity(0.12)).frame(width: 24, height: 3)
                            }
                        }
                    }.padding(20)
                }
                .overlay { RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.08), lineWidth: 0.5) }
                .frame(width: 164, height: 166).rotationEffect(.degrees(-6)).offset(x: -4, y: -18)
                .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.1), radius: 16, x: 0, y: 9)
            LeatherWalletSurface()
                .frame(width: 218, height: 87)
                .overlay {
                    Image(systemName: "wallet.bifold").font(.system(size: 23, weight: .light))
                        .foregroundStyle(walletColor == .brown
                            ? Color(red: 0.96, green: 0.87, blue: 0.75)
                            : walletColor.leatherPalette(in: scheme).ink)
                }
        }.accessibilityHidden(true)
    }
}

// A scene-space clip keeps the shared background visible even between pages.
// The edge travels with the pocket while the surrounding papers leave or return.
private struct PaperViewport: Shape {
    var bottom: CGFloat
    let topInset: CGFloat

    var animatableData: CGFloat {
        get { bottom }
        set { bottom = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY - topInset,
                    width: rect.width, height: max(0, bottom + topInset)))
    }
}

private extension View {
    func walletScreenEdges(in geometry: GeometryProxy) -> some View {
        let top = geometry.safeAreaInsets.top
        let bottom = geometry.safeAreaInsets.bottom
        // Scroll beneath the system bars; preserve safe resting positions with content margins.
        // Use the same native soft edges as lists and receipt detail.
        return self
            .scrollClipDisabled()
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .contentMargins(.top, top, for: .scrollContent)
            .contentMargins(.bottom, bottom, for: .scrollContent)
            .frame(width: geometry.size.width, height: geometry.size.height + top + bottom)
            .offset(y: -top)
    }
}
