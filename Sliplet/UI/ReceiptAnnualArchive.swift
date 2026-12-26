import MetalKit
import SwiftUI

private enum ArchiveLayout {
    static let monthPitch: CGFloat = 46
    static let months: [String] = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        return calendar.monthSymbols
    }()
}

struct AnnualReceiptCount: View {
    let total: Int

    var body: some View {
        Text(total.formatted())
            .font(.system(size: 100, weight: .bold))
            .lineLimit(1).minimumScaleFactor(0.45)
            .accessibilityIdentifier("annualReceiptCount")
    }
}

/// Sample the same fractional month used by the paper shader, not the rounded label.
struct ArchiveCenterFeedback {
    private var previous: CGFloat?
    private var aligned: Int?
    private var lastPulse: TimeInterval?

    mutating func sample(position: CGFloat, manual: Bool, time: TimeInterval) -> Bool {
        defer { previous = position }
        let month = Int(position.rounded())
        guard manual, let previous else {
            aligned = month
            lastPulse = nil
            return false
        }

        // A spring approaches its stop asymptotically. Allow less than one
        // point at the reference pitch, or a center crossed between frames.
        let distance = position - CGFloat(month)
        let before = previous - CGFloat(month)
        let crossed = before * distance < 0 && abs(position - previous) < 1
        guard (0...11).contains(month), aligned != month,
              abs(distance) <= 0.02 || crossed else { return false }

        // Consume even a suppressed crossing so settling cannot replay it.
        aligned = month
        if let lastPulse, time - lastPulse < 0.09 { return false }
        lastPulse = time
        return true
    }
}

// One display clock for the entrance, direct manipulation and free motion.
// Distances are months and velocities are months per second.
@MainActor final class ArchiveMotion {
    private(set) var position: CGFloat
    private(set) var destination: CGFloat?
    private var velocity: CGFloat = 0
    private var previousTranslation: CGFloat?
    private(set) var canTapPaper = false
    private(set) var userDriven = false
    var requestFrame: (() -> Void)?

    init(_ position: CGFloat) { self.position = position }

    var isDragging: Bool { previousTranslation != nil }
    var month: Int { Int(min(11, max(0, position)).rounded()) }

    func place(_ value: CGFloat, manual: Bool = false) {
        userDriven = manual
        previousTranslation = nil
        destination = nil
        position = min(11, max(0, value))
        requestFrame?()
    }

    func preview(_ value: CGFloat) {
        userDriven = false
        position = value
    }

    func drag(translation: CGFloat, reduced: Bool) {
        userDriven = true
        // A touch during coasting catches the stack without opening a receipt list.
        if previousTranslation == nil { canTapPaper = destination == nil }
        if abs(translation) > 0.12 { canTapPaper = false }
        destination = nil
        // SwiftUI may coalesce movement before the first callback. Anchor
        // that sample to the visible pose, including a glide interrupted mid-frame.
        let delta = translation - (previousTranslation ?? translation)
        previousTranslation = translation
        let next = position + delta
        let edge = min(11, max(0, next))
        let excess = next - edge
        if reduced || excess == 0 {
            position = edge
        } else {
            // Resist outward travel only. Reversing direction moves immediately.
            let prior = position - edge
            let outward = delta * excess > 0
            let base = prior * excess > 0 ? prior : 0
            let remaining = max(0, 0.38 - abs(base))
            let gain = remaining * (1 - exp(-abs(excess - base)))
            position = outward ? edge + base + (excess > 0 ? gain : -gain) : next
        }
        requestFrame?()
    }

    func release(speed: CGFloat, reduced: Bool) {
        previousTranslation = nil
        guard !reduced else { return place(CGFloat(month), manual: true) }
        let v = min(32, max(-32, speed))
        let travel = abs(v) < 1.5 ? 0 : v * 0.125
        let end = min(11, max(0, (position + travel).rounded()))
        destination = end
        // Limit outward momentum when there is little runway at an end.
        let limit = 16 * abs(end - position) + 5
        velocity = position < 0 || position > 11 ? 0 : min(limit, max(-limit, v))
        requestFrame?()
    }

    func advance(seconds dt: CGFloat) {
        guard let end = destination else { return }
        // Exact critically damped spring step, independent of refresh rate.
        let offset = position - end
        let slope = velocity + 16 * offset
        let decay = exp(-16 * dt)
        position = end + (offset + slope * dt) * decay
        velocity = (velocity - 16 * slope * dt) * decay
        if abs(position - end) < 0.002 && abs(velocity) < 0.04 {
            position = end
            destination = nil
        }
    }
}

struct ReceiptAnnualArchive: View {
    typealias Year = ReceiptPurchaseOverview.Year
    let years: [Year]
    let scopeTitle: String?
    @AppStorage("sliplet.hapticFeedbackEnabled") private var haptics = true
    @Environment(\.scenePhase) private var scenePhase
    @State private var year: Year
    @State private var landing: Int
    @State private var motion: ArchiveMotion

    private let summary: (String) -> [String]
    private let openWallet: ((String) -> Void)?
    @State private var expanded = false
    @State private var amounts: [String] = []
    private var key: String { String(format: "%04d-%02d", year.id, month + 1) }

    init(years: [Year], initialYear: Int?, scopeTitle: String? = nil, summary: @escaping (String) -> [String] = { _ in [] },
         openWallet: ((String) -> Void)? = nil, close: @escaping () -> Void) {
        self.years = years
        self.scopeTitle = scopeTitle
        self.summary = summary
        self.openWallet = openWallet
        let selected = years.first { $0.id == initialYear } ?? years[0]
        let index = selected.landingMonth()
        _year = State(initialValue: selected)
        _landing = State(initialValue: index)
        _month = State(initialValue: index)
        _motion = State(initialValue: ArchiveMotion(CGFloat(index)))
        self.close = close
    }

    private func reveal() {
        guard !revealed else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.48), completionCriteria: .removed) {
            revealed = true
        } completion: {
            headerReady = true
        }
    }

    private func select(_ selected: Year) {
        guard selected.id != year.id else { return }
        interacted = true
        reveal()
        year = selected
        landing = selected.landingMonth()
        scrub(CGFloat(landing))
    }

    private var canOpen: Bool { openWallet != nil && year.counts[month] > 0 }

    private func showMonth() {
        guard canOpen else { return }
        interacted = true
        scrub(CGFloat(month))
        amounts = summary(key)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.48)) { expanded = true }
    }

    private var monthCount: String {
        switch year.counts[month] {
        case 0: "No receipts"
        case 1: "1 receipt"
        case let n: "\(n) receipts"
        }
    }

    private func barHeight(_ index: Int) -> CGFloat {
        let fraction = CGFloat(year.counts[index]) / CGFloat(max(1, year.peak))
        return 3 + 27 * sqrt(fraction)
    }

    private var monthSummary: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(ReceiptHistory.monthTitle(key)).font(.title2.bold())
                Text(monthCount).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                Divider().padding(.vertical, 4)
                Text("Net spending").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                ForEach(amounts, id: \.self) { amount in
                    Text(amount).font(.title.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.55)
                }
                Button { openWallet?(key) } label: {
                    Label("View in Wallet", systemImage: "arrow.up.right")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent).tint(.black)
                .accessibilityIdentifier("annualWalletMonth")
                .padding(.top, 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("annualMonthSummary")
    }

    @GestureState private var dragging = false
    @State private var month: Int
    @State private var revealed = false
    @State private var headerReady = false
    @State private var interacted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Year in Receipts").font(.headline)
                        if let scopeTitle {
                            Text(scopeTitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                } icon: {
                    Image(systemName: "books.vertical.fill").font(.headline)
                }
                Spacer()
                Button(action: close) { Image(systemName: "xmark").frame(width: 32, height: 32) }
                    .buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Close").accessibilityIdentifier("closeAnnualArchive")
            }
            .padding(.horizontal, 24)
            VStack(alignment: .leading, spacing: 1) {
                AnnualReceiptCount(total: year.total)
                let title = (year.total == 1 ? "Receipt in " : "Receipts in ") + String(year.id)
                if years.count > 1 {
                    Menu {
                        Picker("Year", selection: Binding(get: { year.id }, set: { id in
                            if let selected = years.first(where: { $0.id == id }) { select(selected) }
                        })) {
                            ForEach(years) { item in Text(String(item.id)).tag(item.id) }
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Text(title)
                            Image(systemName: "chevron.down").font(.subheadline.bold())
                        }
                        .font(.title3.bold()).foregroundStyle(.primary)
                        .frame(minHeight: 44)
                    }
                    .tint(.black)
                    .accessibilityIdentifier("annualYearPicker")
                } else {
                    Text(title).font(.title3.bold())
                }
                Text(year.merchantCount == 1 ? "1 merchant" : "Across \(year.merchantCount) merchants")
                    .foregroundStyle(.black.opacity(0.63))
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .offset(y: revealed || reduceMotion ? 0 : 12)
            .opacity(revealed || reduceMotion ? 1 : 0)
            .accessibilityHidden(!headerReady && !reduceMotion)
            .disabled(expanded || (!headerReady && !reduceMotion))
            Spacer(minLength: 0)
            Color.clear
                .aspectRatio(393 / 428, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay {
                    GeometryReader { geo in
                        let unit = geo.size.height / 428
                        let pitch = max(1, unit * ArchiveLayout.monthPitch)
                        PaperSurface(year: year, landing: landing, motion: motion, reduced: reduceMotion,
                                     interacted: interacted, feedbackEnabled: haptics && scenePhase == .active,
                                     expanded: expanded) { next, show in
                            if month != next { month = next }
                            if show { reveal() }
                        }
                        .background { ArchiveWindow(unit: unit).padding(.vertical, -unit * 244) }
                        .accessibilityHidden(true)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .updating($dragging) { _, active, _ in active = true }
                            .onChanged { value in
                                if !interacted { interacted = true }
                                motion.drag(translation: -value.translation.width / pitch, reduced: reduceMotion)
                            }.onEnded { value in
                                let x = 0.5 + (value.startLocation.x - geo.size.width / 2) / max(1, unit * 393)
                                let y = value.startLocation.y / geo.size.height
                                if canOpen, headerReady || reduceMotion, motion.canTapPaper,
                                   abs(value.translation.height) < 8, abs(value.translation.width) < 6,
                                   (0.30...0.70).contains(x), (0.18...0.51).contains(y) {
                                    showMonth()
                                } else {
                                    motion.release(speed: -value.velocity.width / pitch, reduced: reduceMotion)
                                }
                            })
                        .onChange(of: dragging) { _, active in
                            if !active && motion.isDragging {
                                motion.release(speed: 0, reduced: reduceMotion)
                            }
                        }
                        .allowsHitTesting(!expanded)
                        if expanded {
                            monthSummary
                                .frame(width: unit * 286, height: unit * 266)
                                .position(x: geo.size.width / 2, y: unit * 231)
                                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.14).delay(0.34)),
                                                        removal: .opacity.animation(.easeOut(duration: 0.09))))
                        }
                    }
                }
                .zIndex(-1)
            Spacer(minLength: 0)
            Group {
                Button {
                    if expanded {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.48)) { expanded = false }
                    } else { showMonth() }
                } label: {
                    HStack(spacing: 8) {
                        if expanded { Image(systemName: "chevron.left").font(.subheadline.bold()) }
                        Text(expanded ? "Back to year" : ArchiveLayout.months[month]).font(.title3.bold())
                        Spacer(minLength: 0)
                        if !expanded { Text(monthCount).font(.system(.subheadline, design: .monospaced)) }
                        if canOpen && !expanded {
                            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canOpen)
                .accessibilityIdentifier(expanded ? "closeAnnualMonth" : "openAnnualMonth")
                .padding(.horizontal, 24)
                GeometryReader { geo in
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(0..<12) { i in
                            VStack(spacing: 8) {
                                Rectangle().fill(i == month ? Color.orange : .black.opacity(0.3))
                                    .frame(width: i == month ? 10 : 5, height: barHeight(i))
                                Text(String(format: "%02d", i + 1)).font(.system(size: 11, design: .monospaced))
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 62, alignment: .bottom)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        interacted = true
                        scrub(value.location.x / geo.size.width * 12 - 0.5, manual: true)
                    }.onEnded { _ in scrub(CGFloat(motion.month), manual: true) })
                }
                .frame(height: 72)
                .allowsHitTesting(!expanded)
                .padding(.horizontal, 14)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Month")
                .accessibilityHidden(expanded)
                .accessibilityIdentifier("annualMonth")
                .accessibilityValue("\(ArchiveLayout.months[month]), \(monthCount)")
                .accessibilityAdjustableAction { direction in
                    interacted = true
                    month = min(11, max(0, month + (direction == .increment ? 1 : -1)))
                    scrub(CGFloat(month), manual: true)
                }
            }
            .opacity(revealed || reduceMotion ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.32), value: revealed)
        }
        .background { ArchiveWindow.plaster.ignoresSafeArea() }
        .preferredColorScheme(.light)
        .onChange(of: interacted) { _, _ in reveal() }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced {
                scrub(CGFloat(interacted ? motion.month : landing))
                reveal()
            }
        }
        #if DEBUG
        .task {
            guard !reduceMotion, ProcessInfo.processInfo.arguments.contains("--archive-sweep") else { return }
            try? await Task.sleep(for: .seconds(3.5))
            let start = CACurrentMediaTime()
            while !Task.isCancelled && !interacted {
                let t = min(1, (CACurrentMediaTime() - start) / 6)
                let startAngle = acos(Double(landing) / 5.5 - 1)
                scrub(5.5 + 5.5 * cos(startAngle + 2 * .pi * t))
                if t == 1 { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
        }
        #endif
    }

    private func scrub(_ value: CGFloat, manual: Bool = false) {
        motion.place(value, manual: manual)
        month = motion.month
    }
}

// Anchor the window to the raised tab, including when the header changes height.
private struct ArchiveWindow: View {
    let unit: CGFloat
    static let slope: CGFloat = 0.82
    static let reach: CGFloat = 134
    static let core: CGFloat = 0.18
    static let plaster = Color(red: 0.959, green: 0.953, blue: 0.94)

    private static let lightGradient: Gradient = {
        let shade = Color(red: 0.762, green: 0.764, blue: 0.769)
        let sun = Color(red: 1, green: 0.978, blue: 0.924)
        // Sample the shader's smoothstep once for the static backdrop.
        let farShade = Color(red: 0.807, green: 0.809, blue: 0.817)
        let stops = (0...24).map { i -> Gradient.Stop in
            let t = CGFloat(i) / 24
            let x = max(0, (abs(2 * t - 1) - Self.core) / (1 - Self.core))
            let falloff = x * x * (3 - 2 * x)
            return .init(color: sun.mix(with: t < 0.5 ? shade : farShade, by: falloff), location: t)
        }
        return Gradient(stops: stops)
    }()

    var body: some View {
        Canvas(opaque: true) { context, size in
            let plane = Path(CGRect(origin: .zero, size: size))
            let tab = CGPoint(x: size.width / 2, y: size.height / 2 - 107 * unit)
            // A single soft-edged opening. Use the same signed distance as Metal:
            // dot(point - tab, (1, -slope)) ranges from -reach to +reach.
            let dx = Self.reach * unit / (1 + Self.slope * Self.slope)
            let dy = dx * Self.slope
            context.fill(plane, with: .linearGradient(
                Self.lightGradient,
                startPoint: CGPoint(x: tab.x - dx, y: tab.y + dy),
                endPoint: CGPoint(x: tab.x + dx, y: tab.y - dy)
            ))
            // Falloff into the floor and the neutral margins behind the controls.
            context.fill(plane, with: .linearGradient(
                Gradient(stops: [
                    .init(color: Self.plaster, location: 0.06),
                    .init(color: Self.plaster.opacity(0.25), location: 0.25),
                    .init(color: .clear, location: 0.38),
                    .init(color: Self.plaster.opacity(0.38), location: 0.57),
                    .init(color: Self.plaster, location: 0.81)
                ]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)
            ))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PaperSurface: UIViewRepresentable {
    let year: ReceiptPurchaseOverview.Year
    let landing: Int
    let motion: ArchiveMotion
    let reduced: Bool
    let interacted: Bool
    let feedbackEnabled: Bool
    let expanded: Bool

    let preview: (Int, Bool) -> Void

    func makeUIView(context: Context) -> ArchiveView { ArchiveView(year: year, landing: landing, motion: motion, resume: interacted) }
    func updateUIView(_ view: ArchiveView, context: Context) {
        if view.preview == nil && view.unavailable {
            DispatchQueue.main.async { preview(landing, true) }
        }
        view.setExpanded(expanded, reduced: reduced)
        view.feedbackEnabled = feedbackEnabled
        view.preview = preview
        view.updateYear(year, landing: landing)
        view.configure(reduced: reduced, interacted: interacted)
    }
}

private final class ArchiveView: MTKView {
    private var pipeline: MTLRenderPipelineState?
    private var queue: MTLCommandQueue?
    private var sheets: MTLBuffer?
    private var ink: MTLTexture?
    private var grain: MTLTexture?
    // Equal month spacing keeps drag speed independent of the number of receipts.
    private var year: ReceiptPurchaseOverview.Year
    private var landing: Int
    private var lead: Int { landing == 0 ? 1 : max(0, landing - 2) }
    private var count = 0
    private var dividers = [Int]()
    var preview: ((Int, Bool) -> Void)?
    private let motion: ArchiveMotion
    private var expansion: Float = 0
    private var targetExpansion: Float = 0

    func setExpanded(_ expanded: Bool, reduced: Bool) {
        let target: Float = expanded ? 1 : 0
        guard !unavailable, target != targetExpansion || (reduced && expansion != target) else { return }
        targetExpansion = target
        if reduced { expansion = target }
        isPaused = false
    }
    var feedbackEnabled = false
    private var centerFeedback = ArchiveCenterFeedback()
    private lazy var selectionFeedback = UISelectionFeedbackGenerator(view: self)
    private var lastPreview: Int?
    private var didReveal = false
    private var entrance: Float = 0
    private var hasControl = false
    private var lastFrame: CFTimeInterval?
    private var depth: MTLDepthStencilState?

    init(year: ReceiptPurchaseOverview.Year, landing: Int, motion: ArchiveMotion, resume: Bool) {
        self.year = year
        self.landing = landing
        self.motion = motion
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())
        if resume { entrance = 1 } else { motion.preview(CGFloat(lead)) }
        motion.requestFrame = { [weak self] in
            guard let self, !self.unavailable else { return }
            self.hasControl = true
            if self.isPaused {
                self.isPaused = false
            }
        }
        isOpaque = false
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        preferredFramesPerSecond = 120
        do { try prepare() } catch { showError(error) }
    }

    required init(coder: NSCoder) { fatalError() }

    private(set) var unavailable = false

    private func showError(_ error: Error) {
        unavailable = true
        isPaused = true
        let label = UILabel(frame: bounds)
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        label.numberOfLines = 0
        label.textAlignment = .center
        label.text = "Paper preview unavailable"
        addSubview(label)
        #if DEBUG
        print(error)
        #endif
    }

    func updateYear(_ selected: ReceiptPurchaseOverview.Year, landing: Int) {
        guard selected.id != year.id, let device else { return }
        year = selected
        self.landing = landing
        // The index title has already unfolded. Reuse the pipeline and both textures.
        entrance = 1
        motion.place(CGFloat(landing))
        do { try prepareSheets(device) } catch { showError(error) }
    }

    private func prepareSheets(_ device: MTLDevice) throws {
        var data = [SIMD4<Float>]()
        dividers.removeAll(keepingCapacity: true)
        for m in year.counts.indices {
            dividers.append(data.count)
            let n = year.layers(m)
            for i in 0..<n {
                let phase = Float(i) / Float(n)
                data.append([Float(i), Float(m) + phase, i == 0 ? Float(m) : -1, Float(n)])
            }
        }
        count = data.count
        sheets = device.makeBuffer(bytes: data, length: count * MemoryLayout<SIMD4<Float>>.stride)
        guard sheets != nil else { throw CocoaError(.featureUnsupported) }
    }

    private func prepare() throws {
        guard let device, let commands = device.makeCommandQueue() else { throw CocoaError(.featureUnsupported) }
        queue = commands
        let library = try device.makeLibrary(source: Self.source, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        depthStencilPixelFormat = .depth32Float
        descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat
        let test = MTLDepthStencilDescriptor()
        test.depthCompareFunction = .less
        test.isDepthWriteEnabled = true
        depth = device.makeDepthStencilState(descriptor: test)
        descriptor.vertexFunction = library.makeFunction(name: "paperVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "paperColor")
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = colorPixelFormat
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)

        try prepareSheets(device)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let atlas = UIGraphicsImageRenderer(size: CGSize(width: 640, height: 800), format: format).image { _ in
            Self.printIndex(year.id)
            for i in 0..<12 {
                let title = String(ArchiveLayout.months[i].prefix(3)).uppercased() + String(format: "   /   %02d", i + 1)
                // Rasterize the registration bars once so they filter with the label during motion.
                UIColor.black.setFill()
                var x = 464
                for width in [3, 6, 2, 4, 8, 3, 2, 5, 2, 7, 3, 5, 2, 4, 6, 3, 2, 5, 4] {
                    UIRectFill(CGRect(x: x, y: i * 40 + 6, width: width, height: 26))
                    x += width + 3
                }
                (title as NSString).draw(at: CGPoint(x: 24, y: i * 40), withAttributes: [
                    .font: UIFont.monospacedSystemFont(ofSize: 28, weight: .bold), .foregroundColor: UIColor.black
                ])
            }
        }
        guard let image = atlas.cgImage else { throw CocoaError(.featureUnsupported) }
        let width = image.width
        let height = image.height
        let texture = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: width, height: height, mipmapped: true
        )
        guard let atlasTexture = device.makeTexture(descriptor: texture),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let pixels = context.data, let upload = commands.makeCommandBuffer(),
              let blit = upload.makeBlitCommandEncoder() else { throw CocoaError(.featureUnsupported) }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(rect)
        context.draw(image, in: rect)
        atlasTexture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                             withBytes: pixels, bytesPerRow: width)
        blit.generateMipmaps(for: atlasTexture)
        blit.endEncoding()
        upload.commit()
        ink = atlasTexture

        // One small, repeatable fiber tile. It travels with the paper, never with the clock.
        let tile = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: 128, height: 128, mipmapped: false
        )
        guard let grainTexture = device.makeTexture(descriptor: tile) else { throw CocoaError(.featureUnsupported) }
        var seed: UInt32 = 34
        let fibers: [UInt8] = (0..<(128 * 128)).map { _ in
            seed = seed &* 1664525 &+ 1013904223
            return UInt8(seed >> 24)
        }
        fibers.withUnsafeBytes { bytes in
            grainTexture.replace(region: MTLRegionMake2D(0, 0, 128, 128), mipmapLevel: 0,
                            withBytes: bytes.baseAddress!, bytesPerRow: 128)
        }
        grain = grainTexture
    }

    // The title shares the label atlas. Each paper carries one vertical slice.
    private static func printIndex(_ year: Int) {
        func printLine(_ value: String, x: CGFloat, y: CGFloat, font: UIFont, spacing: CGFloat = 0) {
            (value as NSString).draw(at: CGPoint(x: x, y: y + 480), withAttributes: [
                .font: font, .kern: spacing, .foregroundColor: UIColor.black
            ])
        }
        printLine(String(format: "%04d", year), x: 18, y: 8, font: .systemFont(ofSize: 242, weight: .black), spacing: -12)
        printLine("SLIPLET    /    ANNUAL INDEX", x: 23, y: 5,
                  font: .monospacedSystemFont(ofSize: 16, weight: .semibold), spacing: 1.4)
        printLine("01    02    03    04    05    06    07    08    09    10    11    12",
                  x: 24, y: 294, font: .monospacedSystemFont(ofSize: 13, weight: .medium), spacing: 0.8)
    }

    func configure(reduced: Bool, interacted: Bool) {
        if interacted { hasControl = true }
        if reduced && entrance < 1 {
            entrance = 1
            motion.place(interacted ? CGFloat(motion.month) : CGFloat(landing))
        }
    }

    override func draw(_ rect: CGRect) {
        guard let pipeline, let sheets, let ink, let grain, let buffer = queue?.makeCommandBuffer(),
              let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime()
        let dt = Float(min(0.05, now - (lastFrame ?? (now - 1.0 / 120))))
        lastFrame = now
        // Touch takes over translation only. Keep the camera on its original
        // clock until the projection is flat, then skip the unused automatic glide.
        let playing = entrance < 1
        if playing {
            entrance = min(1, entrance + dt / 3.1)
            if hasControl && entrance * 3.1 >= 2.05 { entrance = 1 }
        }
        let time = entrance * 3.1
        if playing && !hasControl {
            // Drive the actual stack and month rail together. A drag takes ownership permanently.
            let t = min(1, max(0, (time - 1.76) / 1.30))
            let glide = t * t * t * (10 + t * (6 * t - 15))
            motion.preview(CGFloat(lead) + CGFloat(landing - lead) * CGFloat(glide))
        } else {
            motion.advance(seconds: CGFloat(dt))
        }
        let position = Float(motion.position)
        let show = time >= 1.27
        let visible = motion.month
        if lastPreview != visible || show != didReveal {
            lastPreview = visible
            if show && !didReveal && feedbackEnabled { selectionFeedback.prepare() }
            didReveal = show
            preview?(visible, show)
        }
        // Share the display clock with the stack. Reverse from the current
        // pose if the user closes the divider while it is still rising.
        let step = dt / 0.48
        expansion += min(step, max(-step, targetExpansion - expansion))
        if expansion == targetExpansion && entrance == 1 && !motion.isDragging && motion.destination == nil {
            isPaused = true
            lastFrame = nil
        }
        var uniforms = SIMD4<Float>(position, Float(count), Float(ArchiveLayout.monthPitch), expansion)
        let aspect = Float(drawableSize.height / drawableSize.width) * 393 / 428
        var layout = SIMD2<Float>(aspect, Float(dividers[visible]))
        encoder.setVertexBytes(&layout, length: MemoryLayout.size(ofValue: layout), index: 3)
        encoder.setDepthStencilState(depth)
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(sheets, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout.size(ofValue: uniforms), index: 1)
        let progress = min(1, time / 2.05)
        let close = 1 - progress * progress * (3 - 2 * progress)
        let scan = min(1, max(0, (time - 0.06) / 0.59))
        var camera = SIMD4<Float>(close, pow(1.52, close), time, scan * scan * (3 - 2 * scan))
        encoder.setVertexBytes(&camera, length: MemoryLayout.size(ofValue: camera), index: 2)
        encoder.setFragmentTexture(ink, index: 0)
        encoder.setFragmentTexture(grain, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count * 2)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()

        // Submit feedback with this frame, without a second SwiftUI update or a timer.
        if centerFeedback.sample(position: CGFloat(position),
                                 manual: feedbackEnabled && motion.userDriven && time >= 2.05 && window != nil,
                                 time: now) {
            selectionFeedback.selectionChanged()
            selectionFeedback.prepare()
        }
    }
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    constant float windowReach = \(ArchiveWindow.reach);
    constant float2 windowRay = float2(\(ArchiveWindow.slope), 1.);

    struct Paper {
        float4 position [[position]];
        float2 uv;
        float4 info;
        float3 light;
        float beam;
        float3 framing;
        float3 index;
    };

    float elevation(float4 s, float cursor) {
        float d = s.y-cursor;
        float lift = 59*exp(-.88*d*d) + (s.z >= 0 ? 17*exp(-.65*d*d) : 0);
        return lift + (s.z >= 0 ? 13 : 1.3*sin(s.x*1.71));
    }

    vertex Paper paperVertex(uint v [[vertex_id]], uint instance [[instance_id]],
                             constant float4 *sheets [[buffer(0)]], constant float4 &u [[buffer(1)]],
                             constant float4 &camera [[buffer(2)]], constant float2 &layout [[buffer(3)]]) {
        float aspect = layout.x;
        // Draw the divider first at its original depth so translucent foreground
        // sheets reveal it instead of punching a hole in its face.
        uint divider = uint(layout.y);
        uint id = instance;
        if (u.w > 0. && instance <= divider)
            id = instance == 0 ? divider : instance - 1;
        float2 uv = float2(v & 1, v >> 1);
        float2 p;
        // Every sheet uses the same translation, including the end months.
        float first = (393.-154.)*.5 - u.x*u.z;
        // Pair each paper with a narrow strip projected from its lower edge.
        // Draw papers front to back, then blend shadows behind them, far to near.
        uint count = uint(u.y);
        bool shadow = id >= count;
        uint i = shadow ? 2*count-1-id : id;
        float4 s = sheets[i];
        float x = first + s.y*u.z;
        float d = s.y-u.x;
        float rise = elevation(s,u.x);
        if (shadow) {
            float height = max(0.,rise);
            float softness = 7. + .34*height;
            float offset = 2. + .21*height;
            float span = mix(-softness,softness+22.,uv.y);
            float along = mix(-softness,154.+softness,uv.x);
            float2 floorPoint = float2(x,323.-.26*x) + float2(along,along*(49./154.));
            // Advance down the ray, accounting for the projected bottom-edge slope.
            float travel = span/(1.-windowRay.x*(49./154.));
            p = floorPoint + windowRay*(offset+travel);
            float2 clip = p/float2(196.5,214)*float2(1,-1)+float2(-1,1);
            clip.x *= aspect;
            float spacing = .578*u.z/s.w;
            float gain = min(.20, .22*spacing/(11.+softness)) * (1.-smoothstep(0.,.19,camera.x));
            gain *= 1.-smoothstep(0.,.32,u.w);
            float z = .5+.5*(float(i)+1.)/(u.y+1.);
            return {float4(clip,z,1),float2(along,span),float4(-2,softness,gain,height+u.w*60.),
                    float3(0),0,float3(p.y,0,0),float3(0)};
        }
        float hot = s.z >= 0 ? 1.-smoothstep(.34,.62,abs(d)) : 0;
        p = float2(x, 197-.26*x-rise) + float2(154*uv.x, 49*uv.x+126*uv.y);
        // Project the previous edge onto this sheet once per vertex, not per pixel.
        float exposed = id == 0 ? 150. : rise-elevation(sheets[id-1],u.x)+.578*u.z*(s.y-sheets[id-1].y);
        // More air and reflected light behind the focal plane. Keep
        // the foreground legible and avoid uniform fog at both ends.
        // The window has finite depth. Lower sheets behind the peak
        // can share its screen-space beam without receiving full sunlight.
        float focus = 1.-smoothstep(.18,1.65,abs(d));
        float3 light = float3(exposed, focus * (.5+.5*saturate(rise/89.)),
                              .61*smoothstep(.70,5.3,d) + .16*smoothstep(1.6,5.5,-d));
        float4 info = float4(s.z,hot,126,s.w == 1. ? -1. : float(id));
        // Signed distance from the skylight, interpolated across each rigid sheet.
        float beam = (p.x-196.5)-windowRay.x*(p.y-107.);
        // Follow the printed divider from an oblique close-up. Near layers
        // travel faster than far ones. At rest this is the original projection.
        float close = camera.x;
        float2 pivot = float2(157.,100.);
        float2 vPaper = p-pivot;
        float depth = d;
        float perspective = 1. + close * clamp(depth*.068,-.35,.45);
        float angle = -.235*close;
        float2 axis = float2(cos(angle),sin(angle));
        float2 rotated = vPaper.x*axis + vPaper.y*float2(-axis.y,axis.x);
        p = pivot + float2(42.,34.)*close + rotated*camera.y/perspective;
        // A flat annual print splits along its registration marks. The strips
        // separate in depth, then unfold into the same quads used for browsing.
        float strip = (float(id)+uv.x)/u.y;
        float phase = .46*float(id)/u.y;
        float turn = smoothstep(.53+phase,1.37+phase,camera.z);
        if (turn < 1.) {
            float2 page = float2(18.+357.*strip,108.+178.5*uv.y);
            float arc = sin(turn*3.14159265);
            page.y += arc*(sheets[id].x*1.25-40.);
            p = mix(page,p,turn);
        }
        // Keep the selected quad in the same draw. Lower the surrounding
        // papers to clear the lip before straightening its face.
        bool selected = id == divider;
        if (selected) {
            float unfold = smoothstep(.23,1.,u.w);
            p = mix(p, float2(28.,31.) + float2(337.,366.)*uv, unfold);
            p.y -= 32.*u.w*(1.-unfold);
        } else {
            // A short accelerating dip plays backwards as a soft ease-out.
            float dip = saturate(u.w / .62);
            p.y += 36. * dip * dip;
        }
        p.x = 196.5 + (p.x-196.5)*aspect;
        float3 index = float3(strip,turn,camera.w);
        return {float4(p/float2(196.5,214)*float2(1,-1)+float2(-1,1),float(id)*.5/(u.y+1),1), uv, info, light, beam, float3(p.y,close,selected ? u.w : -u.w),index};
    }

    fragment float4 paperColor(Paper f [[stage_in]], texture2d<float> ink [[texture(0)]],
                               texture2d<float> grain [[texture(1)]]) {
        float2 q = f.uv;
        if (f.info.x == -2) {
            float radius = f.info.y;
            float end = max(-q.x,q.x-154.);
            float inside = 1.-smoothstep(-radius,radius,end);
            float cast = smoothstep(-radius,radius*.5,q.y)
                       * (1.-smoothstep(2.,radius+22.,q.y));
            float contact = (1.-smoothstep(0.,22.,f.info.w))
                          * (1.-smoothstep(0.,6.5,abs(q.y+1.5)));
            float alpha = inside * (cast*f.info.z + contact*.115)
                        * (1.-smoothstep(391.,427.,f.framing.x));
            return float4(.32,.25,.17,1)*alpha;
        }
        constexpr sampler samp(coord::normalized, filter::linear, mip_filter::linear, address::clamp_to_edge);
        float turn = f.index.y;
        float y = q.y*f.info.z;
        float edge = (1.-q.x)*154.;
        // The exposed lip sees the window. The preceding sheet screens
        // direct light lower down, leaving diffuse fill and warm floor bounce.
        float opening = 1.-smoothstep(\(ArchiveWindow.core),1.,abs(f.beam/windowReach));
        float lip = f.light.x-y;
        // An adjacent sheet shades the face most at the overlap.
        float gap = smoothstep(-16.,13.,lip);
        float sky = 1.-smoothstep(0.,118.,y);
        float bounce = smoothstep(88.,130.,y);
        float focus = f.light.y;
        float direct = opening * (.17+.83*gap) * (.42+.58*sky);
        float3 paper = mix(float3(.66,.632,.606),float3(.819,.811,.801),sky);
        paper += float3(.064,.055,.043)*bounce;
        paper += float3(.111,.087,.051)*focus;
        paper -= float3(.088,.096,.105)*(1.-gap)*(1.-bounce)*smoothstep(0.,12.,edge);
        paper = mix(paper,float3(1.,.986,.947),direct * (.16+.84*focus));
        paper -= .043*(1.-smoothstep(0.,11.,abs(lip)))*smoothstep(0.,9.,edge);
        paper += .025*(1.-smoothstep(0.,1.6,y)) + .016*(1.-smoothstep(0.,1.3,edge));
        // Keep the tab translucent and the ink independent of the light wash.
        float hot = f.info.y*(1.-smoothstep(14.,39.,y));
        float3 amber = mix(float3(.94,.748,.50),float3(1.,.925,.772),opening);
        paper = mix(paper,amber,hot);
        paper = mix(paper,float3(.935,.392,.105),hot*(1.-smoothstep(2.,3.,y)));
        constexpr sampler fiberSampler(coord::normalized, filter::linear, address::repeat);
        float fiber = grain.sample(fiberSampler,q*float2(2.1,2.6)+f.info.w*.13).r;
        paper += (fiber-.5)*.028;
        if (f.info.x >= 0 && y < 18) {
            float a = 1.-ink.sample(samp,float2(q.x,(f.info.x+clamp((y-3.)/11.,0.,.99))/20.)).r;
            if (f.info.w < 0. && q.x > .65) a = 0.;
            paper *= 1.-mix(q.x>.65 ? .23 : .62,.91,f.info.y)*a;
        }
        if (f.info.w == 0 && y > 38) {
            float row = floor((y-38.)/9.);
            float width = .24+.43*fract(sin(row*18.7)*12.);
            float stripe = abs(fract((y-38.)/9.)-.16);
            if (q.x>.07 && (q.x<width || (q.x>.79 && q.x<.94)))
                paper *= .72+.28*smoothstep(.11,.21,stripe);
        }
        paper = mix(paper,float3(.965,.946,.907),f.light.z);
        // Share edge coverage through the handoff so the bottom never pops.
        float flat = smoothstep(.1,.86,f.framing.z);
        paper = mix(paper, float3(1.,.988,.957) + (fiber-.5)*.018, flat);
        paper = mix(paper,float3(.94,.39,.105),flat*(1.-smoothstep(.009,.012,q.y)));
        float fadeStart = mix(406.,304.,smoothstep(0.,.08,f.framing.y));
        float coverage = 1.-smoothstep(fadeStart,427.,f.framing.x);
        coverage *= 1.-smoothstep(.10,.62,-f.framing.z);
        if (turn < .30) {
            float2 printUV = float2(f.index.x,.60+.40*q.y);
            float mask = 1.-ink.sample(samp,printUV).r;
            float scan = f.index.z;
            float band = abs(f.index.x-scan);
            float trace = (1.-smoothstep(.002,.004,band))*(1.-smoothstep(.95,1.,scan));
            float3 color = mix(float3(.12,.115,.095),float3(.97,.36,.09),
                               (1.-smoothstep(.015,.033,band))*(1.-smoothstep(.95,1.,scan)));
            mask = max(mask,trace);
            if (q.y>.88 && q.y<.889) mask = 1.;
            float unfold = smoothstep(.016,.24,turn);
            float alpha = mix(mask,1.,unfold);
            alpha *= coverage;
            return float4(mix(color,paper,unfold)*alpha,alpha);
        }
        return float4(paper,1)*coverage;
    }
    """
}
