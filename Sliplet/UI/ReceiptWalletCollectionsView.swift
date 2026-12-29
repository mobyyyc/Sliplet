import SwiftUI
import UIKit

private struct WalletShelfPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let still = ReceiptAccessibility.reduceMotion(reduceMotion)
        let lifted = configuration.isPressed && !still
        configuration.label
            .scaleEffect(lifted ? 1.045 : 1, anchor: .bottom)
            .offset(y: lifted ? -3 : 0)
            .opacity(still && configuration.isPressed ? 0.7 : 1)
            .animation(still ? nil : .smooth(duration: lifted ? 0.12 : 0.2), value: lifted)
    }
}

struct ReceiptWalletOverview: View {
    let workspace: ReceiptWorkspace
    let open: (ReceiptWalletScope) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var customizing: ReceiptWalletSummary?
    @State private var editor: ReceiptWalletCollection?
    @State private var deletion: ReceiptWalletCollection?
    @State private var error: String?

    var body: some View {
        let today = ReceiptBrowsingPeriod.today()
        let nextItem = ReceiptItemDeadline.upcoming(workspace.orderedReceipts, today: today).first
        NavigationStack {
            ScrollView {
                VStack(spacing: 32) {
                    LazyVGrid(columns: shelfColumns, spacing: 26) {
                        ForEach(workspace.walletSummaries) { wallet in
                            tile(wallet)
                        }
                    }
                    NavigationLink {
                        ReceiptReturnDeadlinesView(workspace: workspace)
                    } label: {
                        HStack(spacing: 12) {
                            Label {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(nextItem == nil ? "Return deadlines" : "Returns & warranties")
                                    if let nextDeadline = nextDeadline(today: today, nextItem: nextItem) {
                                        Text(nextDeadline)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            } icon: {
                                SlipGlyph(symbol: "calendar.badge.clock")
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(minHeight: 44)
                        .modifier(SlipPanel())
                        .contentShape(.rect)
                    }
                    .buttonStyle(SlipPress())
                    .accessibilityIdentifier("openReturnDeadlines")
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .accessibilityIdentifier("walletsOverview")
            .navigationTitle("Wallets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        ReceiptWalletEditor(workspace: workspace, onSave: { open(.collection($0)) })
                    } label: {
                        Label("New wallet", systemImage: "plus").labelStyle(.iconOnly)
                    }
                    .accessibilityIdentifier("createWallet")
                }
            }
            .sheet(item: $customizing) { wallet in
                WalletCustomizer(workspace: workspace, wallet: wallet)
                    .dynamicTypeSize(typeSize)
            }
            .navigationDestination(item: $editor) { wallet in
                ReceiptWalletEditor(workspace: workspace, editing: wallet)
            }
            .alert("Delete wallet?", isPresented: presence($deletion), presenting: deletion) { wallet in
                Button("Delete wallet", role: .destructive) { remove(wallet.id) }
                Button("Cancel", role: .cancel) { deletion = nil }
            } message: { _ in
                Text("Its receipts stay in All Receipts and any other wallets.")
            }
            .alert("Couldn’t delete wallet", isPresented: presence($error)) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
        }
    }

    private func nextDeadline(today: ReceiptDate, nextItem: ReceiptItemDeadline?) -> String? {
        guard let reminders = workspace.returnReminders else { return nil }
        let deadlines = ReceiptReturnDeadlines(receipts: workspace.orderedReceipts, reminders: reminders, today: today)
        if let nextItem, deadlines.upcoming.first.map({ ExactInput.dateText(nextItem.reminder.returnBy) <= ExactInput.dateText($0.returnBy) }) ?? true {
            return nextItem.title + " · " + PurchasePresentation.date(nextItem.reminder.returnBy)
        }
        guard let next = deadlines.upcoming.first else { return nil }
        let due = next.returnBy == today ? "Today" : PurchasePresentation.date(next.returnBy)
        guard let merchant = next.receipt.current.fields.merchant, !merchant.isEmpty else { return due }
        return "\(due) · \(merchant)"
    }

    private var shelfColumns: [GridItem] {
        if typeSize.isAccessibilitySize { return [GridItem(.flexible(), alignment: .top)] }
        return [GridItem(.adaptive(minimum: 134), spacing: 20, alignment: .top)]
    }

    private func tile(_ wallet: ReceiptWalletSummary) -> some View {
        let selected = workspace.walletScope == wallet.scope
        return Button { open(wallet.scope) } label: {
            VStack(spacing: 14) {
                ReceiptWalletThumbnail(wallet: wallet)
                    .aspectRatio(1.55, contentMode: .fit)
                    .frame(maxWidth: 214)
                    .overlay(alignment: .bottomLeading) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(.primary)
                                .background(Color(uiColor: .systemBackground), in: .circle)
                                .overlay(Circle().stroke(Color(uiColor: .systemGroupedBackground), lineWidth: 2))
                                .offset(x: 3, y: 3)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.top, 10)
                VStack(spacing: 3) {
                    Text(wallet.title).font(.headline)
                    Text(wallet.countLabel).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .contentShape(.rect)
        }
        .buttonStyle(WalletShelfPress())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(workspace.walletScope == wallet.scope ? [.isSelected] : [])
        .accessibilityIdentifier("walletTile-\(wallet.id)")
        .overlay(alignment: .topTrailing) {
            Menu {
                Button("Customize", systemImage: "paintpalette") { customizing = wallet }
                if case .collection(let id) = wallet.scope,
                   let collection = workspace.customWallets.first(where: { $0.id == id }) {
                    Button("Edit wallet", systemImage: "pencil") { editor = collection }
                    Button("Delete wallet", systemImage: "trash", role: .destructive) { deletion = collection }
                }
            } label: {
                Label("Options for \(wallet.title)", systemImage: "ellipsis")
                    .labelStyle(.iconOnly).font(.system(size: 15, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .background(.regularMaterial, in: .circle)
                    .overlay(Circle().strokeBorder(.primary.opacity(0.10)))
                    .frame(width: 44, height: 44).contentShape(.circle)
            }
            .accessibilityIdentifier("walletOptions-\(wallet.id)")
        }
    }

    private func remove(_ id: UUID) {
        deletion = nil
        Task {
            do { try await workspace.changeCustomWallets(.delete(id: id)) }
            catch is CancellationError {}
            catch let failure { error = failure.localizedDescription }
        }
    }

    private func presence<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}

struct ReceiptWalletAssignment: View {
    let workspace: ReceiptWorkspace
    let receipts: Set<UUID>
    let finish: () -> Void
    @State private var changes: [UUID: Bool] = [:]
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if !workspace.customWallets.isEmpty {
                    Section {
                        ForEach(workspace.customWallets) { wallet in
                            Button {
                                if changes.removeValue(forKey: wallet.id) == nil {
                                    changes[wallet.id] = !receipts.isSubset(of: workspace.members(of: wallet))
                                }
                            } label: {
                                HStack {
                                    Text(wallet.title).foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: selectionIcon(wallet)).foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityValue(selectionLabel(wallet))
                            .accessibilityIdentifier("assignWallet-\(wallet.id.uuidString)")
                        }
                    } header: {
                        Text(receipts.count == 1 ? "1 receipt" : "\(receipts.count) receipts")
                    } footer: {
                        if workspace.customWallets.contains(where: { $0.rule != nil }) {
                            Text("Your selections override automatic rules.")
                        }
                    }
                }
                Section {
                    NavigationLink {
                        ReceiptWalletEditor(workspace: workspace, receipts: receipts, onSave: { _ in finish() })
                    } label: {
                        Label("New wallet", systemImage: "plus")
                    }
                    .accessibilityIdentifier("createWalletForReceipts")
                }
                if let error { Text(error).foregroundStyle(.secondary) }
            }
            .navigationTitle("Add to Wallet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: finish).disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: commit)
                        .disabled(changes.isEmpty || saving)
                        .accessibilityIdentifier("saveWalletAssignment")
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private func selectionIcon(_ wallet: ReceiptWalletCollection) -> String {
        if let include = changes[wallet.id] { return include ? "checkmark.circle.fill" : "circle" }
        let members = workspace.members(of: wallet)
        if receipts.isSubset(of: members) { return "checkmark.circle.fill" }
        return receipts.isDisjoint(with: members) ? "circle" : "minus.circle"
    }

    private func selectionLabel(_ wallet: ReceiptWalletCollection) -> String {
        switch selectionIcon(wallet) {
        case "checkmark.circle.fill": "Included"
        case "minus.circle": "Some receipts included"
        default: "Not included"
        }
    }

    private func commit() {
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                try await workspace.changeCustomWallets(.assign(receipts: receipts, changes: changes))
                finish()
            } catch is CancellationError {}
            catch let failure { error = failure.localizedDescription }
        }
    }
}

struct ReceiptWalletEditor: View {
    let workspace: ReceiptWorkspace
    let editing: ReceiptWalletCollection?
    let receipts: Set<UUID>
    let onSave: ((UUID) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var color: ReceiptWalletColor
    @State private var rules: ReceiptWalletRuleDraft
    @State private var walletID: UUID
    @State private var saving = false
    @State private var error: String?

    init(workspace: ReceiptWorkspace, editing: ReceiptWalletCollection? = nil, receipts: Set<UUID> = [],
         initialRule: ReceiptWalletRule? = nil, onSave: ((UUID) -> Void)? = nil) {
        self.workspace = workspace
        self.editing = editing
        self.receipts = receipts
        self.onSave = onSave
        _title = State(initialValue: editing?.title ?? "")
        _color = State(initialValue: editing?.color ?? .brown)
        _rules = State(initialValue: ReceiptWalletRuleDraft(editing?.rule ?? initialRule))
        _walletID = State(initialValue: editing?.id ?? UUID())
    }

    var body: some View {
        let preview = rulePreview
        Form {
            Section {
                ReceiptWalletThumbnail(wallet: ReceiptWalletSummary(scope: .all, title: title, color: color,
                                                                  receiptCount: preview?.total ?? editing?.receipts.count ?? receipts.count,
                                                                  paperAppearance: editing?.paperAppearance ?? workspace.walletSettings.paperAppearance))
                    .frame(maxWidth: 200)
                    .frame(maxWidth: .infinity)
                    .frame(height: 112)
                    .padding(.vertical, 8)
                TextField("Wallet name", text: $title)
                    .textInputAutocapitalization(.words)
                    .accessibilityIdentifier("walletName")
                Picker("Wallet color", selection: $color) {
                    ForEach(ReceiptWalletColor.allCases) { preset in Text(preset.title).tag(preset) }
                }
                .accessibilityIdentifier("walletPresetColor")
            }
            Section {
                NavigationLink {
                    ReceiptWalletRuleForm(workspace: workspace, draft: $rules)
                } label: {
                    LabeledContent("Automatically include", value: rules.summary)
                }
                .accessibilityIdentifier("editWalletRules")
                if let error = rules.validation { Text(error).foregroundStyle(.red) }
            }
            if let preview {
                Section {
                    LabeledContent("Will be added", value: "\(preview.added.count)")
                        .accessibilityIdentifier("walletRuleAdded")
                    LabeledContent("Will be removed", value: "\(preview.removed.count)")
                        .accessibilityIdentifier("walletRuleRemoved")
                    NavigationLink("Preview receipts") { ReceiptWalletRulePreviewView(preview: preview) }
                        .accessibilityIdentifier("previewWalletRules")
                } header: { Text("Changes") }
                  footer: { Text("Manual additions and removals are kept.") }
            }
            if let error { Text(error).foregroundStyle(.secondary) }
        }
        .slipEditorScrolling()
        .navigationTitle(editing == nil ? "New wallet" : "Edit wallet")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(ReceiptWalletCollection.title(title).isEmpty || saving || rules.validation != nil)
                    .accessibilityIdentifier("saveWallet")
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private var rulePreview: ReceiptWalletRulePreview? {
        guard rules.validation == nil, rules.rule != nil || editing?.rule != nil else { return nil }
        var proposed = editing ?? ReceiptWalletCollection(id: walletID, title: title, color: color, receipts: receipts)
        proposed.rule = rules.rule
        return ReceiptWalletRulePreview(records: workspace.orderedReceipts, current: editing, proposed: proposed)
    }

    private func save() {
        let change: ReceiptWalletCollectionChange = editing == nil
            ? .create(id: walletID, title: title, color: color, receipts: receipts, rule: rules.rule)
            : .edit(id: walletID, title: title, color: color, rule: rules.rule)
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                try await workspace.changeCustomWallets(change)
                if let onSave { onSave(walletID) } else { dismiss() }
            } catch is CancellationError {}
            catch let failure { error = failure.localizedDescription }
        }
    }
}

private struct WalletCustomizer: View {
    let workspace: ReceiptWorkspace
    let wallet: ReceiptWalletSummary
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var color: ReceiptWalletColor
    @State private var paper: ReceiptPaperAppearance
    @State private var saving = false
    @State private var failed = false

    init(workspace: ReceiptWorkspace, wallet: ReceiptWalletSummary) {
        self.workspace = workspace
        self.wallet = wallet
        _color = State(initialValue: wallet.color)
        _paper = State(initialValue: wallet.paperAppearance)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    VStack(spacing: 16) {
                        ReceiptWalletThumbnail(wallet: ReceiptWalletSummary(
                            scope: wallet.scope, title: wallet.title, color: color,
                            receiptCount: 2, paperAppearance: paper))
                            .aspectRatio(1.55, contentMode: .fit)
                            .frame(maxWidth: 268)
                            .animation(previewAnimation, value: color)
                            .animation(previewAnimation, value: paper)
                        Text(wallet.title)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                            .accessibilityValue("\(color.title) leather, \(paper.title) paper")
                    }
                    .frame(maxWidth: .infinity)
                    choices("Leather", ReceiptWalletColor.allCases, selection: $color, title: \.title) {
                        WalletLeatherSample(color: $0)
                    }
                    choices("Receipt paper", ReceiptPaperAppearance.allCases, selection: $paper, title: \.title) {
                        WalletPaperSample(paper: $0)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 24)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Customize")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(saving || (color == wallet.color && paper == wallet.paperAppearance))
                        .accessibilityIdentifier("saveWalletAppearance")
                }
            }
            .interactiveDismissDisabled(saving)
            .alert("Couldn’t save appearance", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: { Text("Please try again.") }
        }
    }

    private var previewAnimation: Animation? {
        ReceiptAccessibility.reduceMotion(reduceMotion) ? nil : .smooth(duration: 0.22)
    }

    private func choices<T: Identifiable & Equatable, Sample: View>(
        _ heading: String, _ presets: [T], selection: Binding<T>, title: KeyPath<T, String>,
        @ViewBuilder sample: @escaping (T) -> Sample
    ) -> some View {
        let accessible = typeSize.isAccessibilitySize
        let columns = accessible ? 1 : (typeSize > .large && presets.count > 3 ? 2 : presets.count)
        let layout = accessible ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 6))
        return VStack(alignment: .leading, spacing: 10) {
            Text(heading).font(.headline).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: columns), spacing: 14) {
                ForEach(presets) { preset in
                    let selected = selection.wrappedValue == preset
                    Button {
                        selection.wrappedValue = preset
                    } label: {
                        layout {
                            sample(preset)
                                .frame(width: accessible ? 72 : nil, height: 60)
                                .shadow(color: .black.opacity(0.13), radius: 3, y: 2)
                                .overlay {
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 24, height: 24)
                                            .background(.black.opacity(0.75), in: .circle)
                                            .overlay(Circle().strokeBorder(.white.opacity(0.6)))
                                    }
                                }
                                .padding(4)
                                .overlay {
                                    if selected {
                                        RoundedRectangle(cornerRadius: 17).strokeBorder(.primary, lineWidth: 2)
                                    }
                                }
                                .accessibilityHidden(true)
                            Text(preset[keyPath: title])
                                .font(accessible ? .body : .footnote)
                                .fontWeight(selected ? .semibold : .regular)
                                .foregroundStyle(selected ? .primary : .secondary)
                                .multilineTextAlignment(accessible ? .leading : .center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: accessible ? .leading : .center)
                        .contentShape(.rect)
                    }
                    .buttonStyle(SlipPress())
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .disabled(saving)
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await workspace.customizeWallet(wallet.scope, color: color, paper: paper)
                dismiss()
            } catch { failed = true }
        }
    }
}

struct ReceiptWalletThumbnail: View {
    @Environment(\.colorScheme) private var scheme
    let wallet: ReceiptWalletSummary

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack(alignment: .bottom) {
                WalletBackPanel().frame(height: height * 0.59)
                if wallet.receiptCount > 0 {
                    paper(width: geometry.size.width * 0.72, height: height * 0.61)
                        .rotationEffect(.degrees(-5))
                        .offset(x: -geometry.size.width * 0.045, y: -height * 0.29)
                }
                if wallet.receiptCount > 1 {
                    paper(width: geometry.size.width * 0.72, height: height * 0.61)
                        .rotationEffect(.degrees(3))
                        .offset(x: geometry.size.width * 0.04, y: -height * 0.25)
                }
                LeatherWalletSurface().frame(height: height * 0.52)
                    .overlay(alignment: .bottomTrailing) {
                        if let symbol = wallet.symbol {
                            Image(systemName: symbol).font(.system(size: 13))
                                .foregroundStyle(wallet.color == .ivory ? Color.black : .white).padding(12)
                        }
                    }
            }
            .frame(width: geometry.size.width, height: height, alignment: .bottom)
        }
        .environment(\.receiptWalletColor, wallet.color)
        .accessibilityHidden(true)
    }

    private var ink: Color { wallet.paperAppearance.paperScheme(in: scheme) == .dark ? .white : .black }

    private func paper(width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(wallet.paperAppearance.paperColor(in: scheme))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.12)))
            VStack(alignment: .leading, spacing: 4) {
                ForEach([0.59, 0.75, 0.66], id: \.self) { fraction in
                    Capsule().fill(ink.opacity(0.2)).frame(width: width * fraction, height: 1)
                }
            }
            .padding(7)
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(0.16), radius: 3, y: 2)
    }
}

struct WalletPageVisibility: ViewModifier {
    let paging: ReceiptWalletPaging
    let current: Bool

    func body(content: Content) -> some View {
        // Keep layout and scroll state warm, but hide idle neighbors from compositing and accessibility.
        content.opacity(current || paging.tracking || paging.settling ? 1 : 0)
    }
}

// Only this modifier observes per-frame drag changes. Keep paper layout out of the pan.
struct WalletTrackOffset: ViewModifier {
    let paging: ReceiptWalletPaging

    func body(content: Content) -> some View {
        content.offset(x: paging.dragX)
    }
}

@MainActor @Observable
final class ReceiptWalletPaging {
    private(set) var dragX: CGFloat = 0
    var width: CGFloat = 1
    private(set) var settling = false
    private(set) var tracking = false
    private(set) var previewScope: ReceiptWalletScope?

    func neighbor(_ workspace: ReceiptWorkspace, direction: Int) -> ReceiptWalletSummary? {
        guard let index = workspace.walletSummaries.firstIndex(where: { $0.scope == workspace.walletScope }),
              workspace.walletSummaries.indices.contains(index + direction) else { return nil }
        return workspace.walletSummaries[index + direction]
    }

    @ObservationIgnored private var originX: CGFloat = 0
    @ObservationIgnored private var flight: Flight?
    var pocketHeight: CGFloat = 110

    // Own only the short release animation. A new pan can take the last rendered
    // offset directly, without estimating a SwiftUI animation's presentation value.
    @MainActor private final class Flight {
        weak var paging: ReceiptWalletPaging?
        weak var workspace: ReceiptWorkspace?
        let source: ReceiptWalletScope
        let destination: ReceiptWalletScope?
        let from, to, slope: CGFloat
        let start = CACurrentMediaTime()
        let duration: TimeInterval
        var link: CADisplayLink?

        init(_ paging: ReceiptWalletPaging, workspace: ReceiptWorkspace, destination: ReceiptWalletScope?,
             to: CGFloat, velocity: CGFloat) {
            self.paging = paging
            self.workspace = workspace
            self.source = workspace.walletScope
            self.destination = destination
            self.from = paging.dragX
            self.to = to
            let distance = to - from
            let fraction = min(1, abs(distance) / max(1, paging.width))
            let towardTarget = max(0, velocity * (distance < 0 ? -1 : 1))
            duration = min(0.34, max(0.12, 0.09 + 0.25 * sqrt(fraction) - towardTarget / 20000))
            // A held drag should settle promptly, without the old second acceleration.
            slope = min(3, max(1.65, towardTarget * duration / abs(distance)))
            let link = CADisplayLink(target: self, selector: #selector(tick))
            self.link = link
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
        }

        @objc func tick(_ sender: CADisplayLink) {
            guard let paging, let workspace, paging.flight === self else { sender.invalidate(); return }
            guard workspace.active, !workspace.privacyCovered, !workspace.searching,
                  workspace.flow == .wallet, workspace.walletScope == source else { paging.reset(); return }
            let t = min(1, max(0, (sender.targetTimestamp - start) / duration))
            if t >= 1 {
                paging.finish(destination, workspace: workspace)
            } else {
                let remaining = 1 - t
                let progress = 1 - remaining * remaining * (1 + (2 - slope) * t)
                paging.move(to: from + (to - from) * progress, workspace: workspace)
            }
        }
    }

    // Use the visible offset even when a second gesture has rebased the track.
    // A small dead band keeps a resting thumb from repeatedly ticking at halfway.
    private func move(to offset: CGFloat, workspace: ReceiptWorkspace) {
        if dragX != offset { dragX = offset }
        let current = workspace.walletScope
        let threshold = previewScope != nil && previewScope != current ? 0.47 : 0.5
        let page = abs(offset) >= width * threshold
            ? neighbor(workspace, direction: offset < 0 ? 1 : -1)?.scope ?? current
            : current
        if previewScope != page { previewScope = page }
    }

    func reset() {
        flight?.link?.invalidate()
        flight = nil
        settling = false
        tracking = false
        previewScope = nil
        dragX = 0
        originX = 0
    }

    private func finish(_ destination: ReceiptWalletScope?, workspace: ReceiptWorkspace) {
        if let destination, !workspace.saving { workspace.selectWallet(destination) }
        reset()
    }

    private func catchTrack(_ workspace: ReceiptWorkspace) {
        let offset = dragX
        let previous = flight
        reset()
        originX = offset
        // Rebase the same two visible pages around the pending wallet. If the
        // track hasn't crossed the origin yet, keep the outgoing page mounted.
        if let previous, let destination = previous.destination, previous.source == workspace.walletScope,
           offset * previous.to >= 0, !workspace.saving {
            workspace.selectWallet(destination)
            if workspace.walletScope == destination { originX -= previous.to }
        }
        if originX != 0, neighbor(workspace, direction: originX < 0 ? 1 : -1) == nil {
            originX /= 0.15
        }
        tracking = true
    }

    func gesture(workspace: ReceiptWorkspace, reduceMotion: Bool) -> WalletHorizontalPan {
        WalletHorizontalPan { [weak self] phase, translation, velocity in
            guard let self else { return }
            guard workspace.active, !workspace.privacyCovered, !workspace.searching, workspace.flow == .wallet else {
                self.reset()
                return
            }
            if phase == .began {
                guard !self.tracking else { return }
                self.catchTrack(workspace)
            }
            guard self.tracking else { return }
            let direction = (translation == 0 ? velocity : translation) < 0 ? 1 : -1
            let next = self.neighbor(workspace, direction: direction)
            switch phase {
            case .began, .changed:
                let x = min(self.width, max(-self.width, self.originX + translation))
                // Apply resistance only beyond an actual edge, never to the
                // remaining travel of a wallet already moving toward that edge.
                let travel = x < 0 ? 1 : -1
                let beyondEdge = travel == direction ? next == nil : self.neighbor(workspace, direction: travel) == nil
                let offset = reduceMotion ? 0 : (beyondEdge ? x * 0.15 : x)
                self.move(to: offset, workspace: workspace)
            case .ended, .cancelled, .failed:
                self.tracking = false
                let projected = translation + velocity * 0.14
                let commit = phase == .ended && !workspace.saving && translation * projected > 0 &&
                    (abs(translation) >= self.width * 0.23 || (abs(translation) > 21 && abs(projected) >= self.width * 0.40))
                let destination = commit ? next?.scope : nil
                let target = destination == nil ? 0 : -CGFloat(direction) * self.width
                guard !reduceMotion, abs(target - self.dragX) > 0.5 else {
                    self.finish(destination, workspace: workspace)
                    return
                }
                self.settling = true
                self.flight = Flight(self, workspace: workspace, destination: destination, to: target,
                                     velocity: phase == .ended ? velocity : 0)
            default: break
            }
        }
    }
}

struct WalletHorizontalPan: UIGestureRecognizerRepresentable {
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
