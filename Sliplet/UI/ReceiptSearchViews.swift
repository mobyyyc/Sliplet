import SwiftUI

/// Let the native push settle before the keyboard changes the destination's safe area.
struct SearchScreenAppearance: UIViewControllerRepresentable {
    let action: () -> Void

    func makeUIViewController(context: Context) -> Observer { Observer() }

    func updateUIViewController(_ controller: Observer, context: Context) {
        controller.action = action
    }

    final class Observer: UIViewController {
        var action: (() -> Void)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            action?()
        }
    }
}

private enum PurchaseAction: Identifiable, Hashable {
    case history(PurchaseEndpoint), shopping(PurchaseEndpoint)
    var id: Self { self }
}

private extension View {
    func purchaseSheet(_ action: Binding<PurchaseAction?>, workspace: ReceiptWorkspace) -> some View {
        sheet(item: action) { selection in
            if workspace.active && !workspace.privacyCovered {
                switch selection {
                case .history(let purchase):
                    NavigationStack {
                        PurchaseHistoryView(workspace: workspace, endpoint: purchase)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { action.wrappedValue = nil }
                                        .accessibilityIdentifier("closePurchaseHistory")
                                }
                            }
                    }
                case .shopping(let purchase):
                    ShoppingListView(workspace: workspace, adding: purchase)
                }
            } else { ReceiptLockScreen() }
        }
    }
}

/// History opens a reading surface directly; only the home wallet lifts a paper from its stack.
struct ReceiptSearchDetailView: View {
    @Bindable var workspace: ReceiptWorkspace
    let editNote: () -> Void
    let editTags: () -> Void
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var revealed = false
    @State private var placedMatch: PurchaseEndpoint?
    @State private var purchaseAction: PurchaseAction?
    private var reduceMotion: Bool { ReceiptAccessibility.reduceMotion(systemReduceMotion) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let record = workspace.selected {
                    receipt(record, proxy: proxy)
                }
            }
            // Context and paper scroll together, including when jumping to a line.
            .scrollClipDisabled().scrollEdgeEffectStyle(.soft, for: .vertical)
            .accessibilityIdentifier("detailScreen")
        }
        .onAppear {
            withAnimation(.easeOut(duration: reduceMotion ? 0.12 : 0.22)) { revealed = true }
        }
        .purchaseSheet($purchaseAction, workspace: workspace)
    }

    private func receipt(_ record: ReceiptRecord, proxy: ScrollViewProxy) -> some View {
        let match = workspace.searchMatch
        let endpoint = match.flatMap { currentItem($0, in: record) }.map { PurchaseEndpoint(receiptID: record.id, lineID: $0) }
        return VStack(alignment: .leading, spacing: 20) {
            if match?.basis == .note, let note = record.note {
                ReceiptNoteSummary(text: note, edit: editNote).padding(.horizontal, 30)
            } else if let match, match.basis != .note, endpoint == nil,
                      match.basis != .merchant || match.matchedText != record.current.fields.merchant {
                ReceiptSearchContext(workspace: workspace, match: match)
            }
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    if !ReceiptCompletion.isComplete(record) {
                        Label("Needs review", systemImage: "exclamationmark.circle")
                    }
                    Spacer()
                    if record.isStarred { Image(systemName: "star.fill").accessibilityLabel("Starred") }
                }
                .font(.footnote.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                ReceiptPaper(fields: record.current.fields, input: workspace.readerInput,
                             reviewed: ReceiptCompletion.isComplete(record), taxedMarkers: record.original.paperTaxedMarkers,
                             highlightedLineID: endpoint?.lineID, editLine: { workspace.openDetailLine($0) },
                             openMatchedPurchaseHistory: endpoint.map { purchase in { purchaseAction = .history(purchase) } },
                             addMatchedPurchase: endpoint.map { purchase in { purchaseAction = .shopping(purchase) } },
                             matchedItemVisibility: endpoint.map { purchase in
                                 { visible in positionMatch(purchase, alreadyVisible: visible, proxy: proxy) }
                             })
                VStack(alignment: .leading, spacing: 18) {
                    if !record.tags.isEmpty { ReceiptTagSummary(tags: record.tags, edit: editTags) }
                    if match?.basis != .note, let note = record.note { ReceiptNoteSummary(text: note, edit: editNote) }
                    if workspace.image == nil && workspace.errorMessage == nil {
                        ProgressView("Loading original").font(.footnote)
                    }
                    if let error = workspace.errorMessage { Text(error).font(.subheadline) }
                    if record.current.fields.currency == nil {
                        Text("Currency needs confirmation. Edit to check the saved amounts.").font(.footnote)
                    }
                }
            }
            .padding(.horizontal, 30)
            .opacity(revealed ? 1 : 0)
            .offset(y: reduceMotion || revealed ? 0 : 12)
        }
        .padding(.top, 12).padding(.bottom, 24)
    }

    private func positionMatch(_ purchase: PurchaseEndpoint, alreadyVisible: Bool, proxy: ScrollViewProxy) {
        // Place a deep match on first layout, then let the reader scroll freely.
        guard placedMatch != purchase else { return }
        placedMatch = purchase
        guard !alreadyVisible else { return }
        Task { @MainActor in
            guard workspace.flow == .detail, workspace.searching,
                  workspace.selected?.id == purchase.receiptID, workspace.searchMatch?.itemID == purchase.lineID else { return }
            withTransaction(Transaction(animation: nil)) { proxy.scrollTo(purchase.lineID, anchor: .center) }
        }
    }

    private func currentItem(_ match: ReceiptSearchIndex.Match, in record: ReceiptRecord) -> UUID? {
        guard !match.originalOnly, let id = match.itemID,
              record.current.fields.items.contains(where: { $0.id == id }) else { return nil }
        return id
    }

}

struct ReceiptSearchResultsView: View {
    @Bindable var workspace: ReceiptWorkspace
    @Binding var selectedReceipts: Set<UUID>?
    var showReturn: () -> Void
    var requestDelete: (ReceiptRecord) -> Void
    var dismissKeyboard: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var originalRow: ReceiptBrowsingSnapshot.Row?
    @State private var pendingRestore: ReceiptBrowsingAnchor?
    @State private var userScrolled = false
    @State private var scrollAccess = ReceiptListScrollAccess()
    @State private var purchaseAction: PurchaseAction?
    init(workspace: ReceiptWorkspace, selectedReceipts: Binding<Set<UUID>?>,
         showReturn: @escaping () -> Void, requestDelete: @escaping (ReceiptRecord) -> Void, dismissKeyboard: @escaping () -> Void) {
        self.workspace = workspace
        _selectedReceipts = selectedReceipts
        self.showReturn = showReturn
        self.requestDelete = requestDelete
        self.dismissKeyboard = dismissKeyboard
        _pendingRestore = State(initialValue: workspace.browseAnchor)
    }
    private var isActiveSurface: Bool { workspace.flow == .wallet && workspace.searching }

    var body: some View {
        GeometryReader { geometry in
            let viewportBottom = geometry.frame(in: .global).maxY
            ScrollViewReader { proxy in
                List {
                    if workspace.browsing.sections.isEmpty {
                        Section {
                            emptyState
                        } header: { resultCount.id("browse-top") }
                    }
                    ForEach(workspace.browsing.sections) { section in
                        Section {
                            ForEach(rowsForDisplay(in: section)) { row in
                                resultRow(row, viewportBottom: viewportBottom)
                            }
                        } header: {
                            let first = section.id == workspace.browsing.sections.first?.id
                            let inlineCount = workspace.browsing.sections.count == 1 && !typeSize.isAccessibilitySize
                            VStack(alignment: .leading, spacing: 12) {
                                if first && !inlineCount { resultCount.id("browse-top") }
                                HStack(spacing: 10) {
                                    Text(section.title).font(.headline).foregroundStyle(Color(uiColor: .label))
                                        .layoutPriority(1)
                                    if !typeSize.isAccessibilitySize { SlipPerforation() }
                                    if inlineCount { resultCount.fixedSize().id("browse-top") }
                                }
                            }.textCase(nil)
                        }
                    }
                }
                .allowsHitTesting(!workspace.updatingSearch)
                .accessibilityHidden(workspace.updatingSearch)
                .listStyle(.insetGrouped).listSectionSpacing(16)
                .autocorrectionDisabled()
                .scrollDismissesKeyboard(.never)
                .scrollBounceBehavior(.always, axes: .vertical)
                .scrollEdgeEffectStyle(.soft, for: .vertical)
                .onAppear { if isActiveSurface { restore(using: proxy) } }
                .onChange(of: isActiveSurface) { _, active in
                    userScrolled = false
                    if active { restore(using: proxy) }
                    else { pendingRestore = nil }
                }
                .onChange(of: workspace.browseVersion) { _, _ in
                    if isActiveSurface {
                        if workspace.browseAnchor == nil {
                            pendingRestore = nil
                            scrollAccess.scrollToStart()
                            proxy.scrollTo("browse-top", anchor: .top)
                        } else { restore(using: proxy) }
                    }
                }
                .onScrollPhaseChange { _, phase in
                    guard isActiveSurface else { return }
                    if phase == .interacting, scrollAccess.isDraggingDown {
                        dismissKeyboard()
                    }
                    if phase == .tracking || phase == .interacting { userScrolled = true; pendingRestore = nil }
                    guard phase == .idle, userScrolled, pendingRestore == nil else { return }
                    userScrolled = false
                    let first = scrollAccess.rowFrames.filter { $0.value.minY >= scrollAccess.visibleTop && $0.value.minY < viewportBottom }
                        .min { $0.value.minY < $1.value.minY }
                    if let first, let index = workspace.browsing.indexByID[first.key] {
                        remember(workspace.browsing.rows[index])
                    }
                }
            }
        }
        .purchaseSheet($purchaseAction, workspace: workspace)
        .sheet(item: $originalRow) { row in
            ReceiptSourceView(workspace: workspace, searchRow: row)
        }
        .onChange(of: workspace.privacyCovered || !isActiveSurface) { _, hidden in
            if hidden { originalRow = nil }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if workspace.hasArchivedSearchMatch {
            searchRecovery(title: "Matches in archive", symbol: "archivebox",
                           button: "Include archived", identifier: "includeArchivedSearchMatches") {
                workspace.includeArchived = true
            }
        } else if workspace.hasMatchOutsidePurchaseFilters {
            searchRecovery(title: typeSize.isAccessibilitySize ? nil : "Matches outside filters",
                           symbol: "line.3.horizontal.decrease.circle",
                           button: "Clear purchase filters", identifier: "clearSearchPurchaseFilters",
                           hint: "Clears the store, tag, date and total filters.",
                           action: workspace.clearPurchaseFiltersForSearch)
        } else {
            let hasQuery = !workspace.displayedQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ContentUnavailableView(hasQuery ? "No matches" : "No receipts here",
                systemImage: hasQuery ? "magnifyingglass" : "doc.text",
                description: Text(workspace.displayedQuery.count > 512 ? "Use a shorter search." :
                    hasQuery ? "Try a different merchant, item or item code." :
                    workspace.hasBrowseFilters ? "Try clearing a filter." : "Try a merchant, item or item code."))
        }
    }

    private func searchRecovery(title: String?, symbol: String, button: String, identifier: String,
                                hint: String = "", action: @escaping () -> Void) -> some View {
        VStack(spacing: 16) {
            if let title {
                Label(title, systemImage: symbol)
                    .labelStyle(.titleAndIcon)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            Button(button, action: action)
                .buttonStyle(ReceiptSecondaryStyle())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHint(hint)
                .accessibilityIdentifier(identifier)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, title == nil ? 8 : 24)
    }

    private var resultCount: some View {
        Text("\(workspace.browsing.receiptCount) \(workspace.browsing.receiptCount == 1 ? "receipt" : "receipts")")
            .font(.footnote.monospacedDigit()).foregroundStyle(Color(uiColor: .secondaryLabel)).accessibilityIdentifier("searchResultCount")
            .background { scrollProbe }
    }
    private var scrollProbe: some View {
        ReceiptListScrollProbe { scroll in
            scrollAccess.view = scroll
            DispatchQueue.main.async { completeRestore() }
        }.frame(width: 0, height: 0).accessibilityHidden(true).allowsHitTesting(false)
    }
    private func restore(using proxy: ScrollViewProxy) {
        guard let anchor = workspace.browseAnchor, workspace.browsing.indexByID[anchor.rowID] != nil else {
            pendingRestore = nil
            return
        }
        pendingRestore = anchor
        // The retained List normally already has the tapped row on screen.
        // Resolve by identity only when a data change moved its replacement offscreen.
        if scrollAccess.rowFrames[anchor.rowID] == nil {
            proxy.scrollTo(anchor.rowID, anchor: .center)
        } else {
            completeRestore()
        }
    }
    private func completeRestore() {
        guard let anchor = pendingRestore, let frame = scrollAccess.rowFrames[anchor.rowID], frame.maxY > 0 else { return }
        if scrollAccess.align(row: frame, to: anchor.y) { pendingRestore = nil }
    }
    private func remember(_ row: ReceiptBrowsingSnapshot.Row) {
        let frame = scrollAccess.rowFrames[row.id] ?? .zero
        workspace.browseAnchor = ReceiptBrowsingAnchor(rowID: row.id, receiptID: row.record.id, y: frame.minY)
        workspace.searchReturnID = row.id
    }
    private func rowsForDisplay(in section: ReceiptBrowsingSnapshot.Section) -> [ReceiptBrowsingSnapshot.Row] {
        guard selectedReceipts != nil else { return section.rows }
        return section.rows.filter { workspace.browsing.firstRowByReceipt[$0.record.id] == $0.id }
    }

    private func resultRow(_ row: ReceiptBrowsingSnapshot.Row, viewportBottom: CGFloat) -> some View {
        let selecting = selectedReceipts != nil
        let selected = selectedReceipts?.contains(row.record.id) == true
        return HStack(spacing: 6) {
            Button {
                if var ids = selectedReceipts {
                    if !ids.insert(row.record.id).inserted { ids.remove(row.record.id) }
                    selectedReceipts = ids
                } else {
                    remember(row)
                    dismissKeyboard()
                    workspace.open(row.record, match: row.match)
                }
            } label: {
                HStack(spacing: 12) {
                    if selecting {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(selected ? Color.primary : Color.secondary)
                            .accessibilityHidden(true)
                    }
                    SearchResultLabel(record: row.record, match: selecting ? nil : row.match, query: workspace.displayedQuery)
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(ReceiptRowPressStyle()).accessibilityIdentifier(row.identifier)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .contextMenu {
                if !selecting {
                    if let match = row.match, !match.originalOnly, let id = match.itemID,
                       row.record.current.fields.items.contains(where: { $0.id == id }) {
                        let purchase = PurchaseEndpoint(receiptID: row.record.id, lineID: id)
                        Button("Purchase history", systemImage: "clock.arrow.circlepath") {
                            remember(row)
                            dismissKeyboard()
                            purchaseAction = .history(purchase)
                        }
                        .accessibilityIdentifier("searchOpenHistory")
                        Button("Add to Shopping List", systemImage: "checklist") {
                            remember(row)
                            dismissKeyboard()
                            purchaseAction = .shopping(purchase)
                        }
                        .accessibilityIdentifier("searchAddPurchaseToShoppingList")
                        Divider()
                    }
                    Button("Split receipt", systemImage: "person.2") {
                        remember(row)
                        dismissKeyboard()
                        workspace.open(row.record, match: row.match) { workspace.splitVisible = true }
                    }
                    .accessibilityIdentifier("searchSplitReceipt")
                    if let reminders = workspace.returnReminders,
                       reminders[row.record.id] != nil || ReceiptRefundLink.isPurchase(row.record) {
                        let reminder = reminders[row.record.id]
                        Button(reminder?.isHandled == true ? "Return details" :
                               reminder == nil ? "Set return reminder" : "Edit return reminder", systemImage: "bell") {
                            remember(row)
                            dismissKeyboard()
                            workspace.open(row.record, match: row.match, onReady: showReturn)
                        }
                        .accessibilityIdentifier("searchReturnReminder")
                    }
                }
            }
            if !selecting {
                Button {
                    remember(row)
                    dismissKeyboard()
                    originalRow = row
                } label: {
                    Image(systemName: "doc.viewfinder")
                        .font(.body).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("View original")
                .accessibilityHint(row.record.current.fields.merchant ?? String(localized: "Receipt"))
                .accessibilityIdentifier("viewOriginal-" + row.identifier)
            }
        }
        .id(row.id)
        .background { scrollProbe }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            if frame.maxY >= -80 && frame.minY <= viewportBottom + 80 { scrollAccess.rowFrames[row.id] = frame }
            else { scrollAccess.rowFrames.removeValue(forKey: row.id) }
            if pendingRestore?.rowID == row.id { completeRestore() }
        }
        .onDisappear { scrollAccess.rowFrames.removeValue(forKey: row.id) }
        .receiptSwipeActions(row.record, identifier: row.identifier, enabled: !selecting) { action in
            remember(row)
            if action == .delete { requestDelete(row.record) }
            else { workspace.organize(row.record, action: action) }
        }
    }
}

private struct SearchResultLabel: View {
    let record: ReceiptRecord
    let match: ReceiptSearchIndex.Match?
    let query: String
    @Environment(\.dynamicTypeSize) private var typeSize

    private var itemMatch: ReceiptSearchIndex.Match? {
        guard let match, match.basis != .merchant, match.basis != .note else { return nil }
        return match
    }

    var body: some View {
        let fields = record.current.fields
        let item = itemMatch?.itemID.flatMap { id in fields.items.first { $0.id == id } }
        let amount = itemMatch == nil ? fields.total : item?.amount
        let merchantName = fields.merchant ?? String(localized: "Merchant missing")

        VStack(alignment: .leading, spacing: 6) {
            if let amount {
                let price = PurchasePresentation.price(amount)
                PurchaseAmountColumns(maximumTrailingFraction: typeSize.isAccessibilitySize ? 0.44 : 0.52) {
                    merchant(merchantName)
                    SpendingAmount(value: price, code: amount.currency.code)
                        .accessibilityLabel((itemMatch == nil ? "Receipt total, " : "Item total, ") + price)
                }
            } else {
                merchant(merchantName)
            }

            if let itemMatch {
                let name = item?.paperName ?? itemMatch.title
                if typeSize.isAccessibilitySize {
                    itemName(name)
                    date(fields.purchaseDate)
                } else {
                    PurchaseAmountColumns {
                        itemName(name).lineLimit(2)
                        date(fields.purchaseDate)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
                if itemMatch.basis == .sku {
                    Text("Item code " + itemMatch.matchedText).font(.caption).foregroundStyle(.secondary)
                } else if itemMatch.basis == .originalSKU {
                    Text("Original code " + itemMatch.matchedText).font(.caption).foregroundStyle(.secondary)
                }
                if itemMatch.originalOnly {
                    Label("Original text only", systemImage: "doc.text.magnifyingglass").font(.caption).foregroundStyle(.secondary)
                } else if item?.amount == nil {
                    Text("Price unavailable").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                let metadata = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 10))
                metadata {
                    date(fields.purchaseDate)
                    if record.isStarred { Label("Starred", systemImage: "star.fill").labelStyle(.iconOnly) }
                    if !ReceiptCompletion.isComplete(record) {
                        Label("Needs review", systemImage: "exclamationmark.circle")
                    }
                }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
                if amount == nil { Text("Total missing").font(.caption).foregroundStyle(.secondary) }
                if let match, match.basis == .note {
                    Label(noteExcerpt(match.matchedText), systemImage: "note.text")
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        .accessibilityIdentifier("searchNoteExcerpt")
                } else if let match, match.matchedText != fields.merchant {
                    Text("Original name: " + match.matchedText).font(.caption).foregroundStyle(.secondary)
                }
            }
            if record.isArchived {
                Label("Archived", systemImage: "archivebox").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func merchant(_ name: String) -> some View {
        highlighted(name, merchant: true)
            .font(.headline)
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
            .minimumScaleFactor(0.75)
            .accessibilityLabel(name)
    }

    private func date(_ value: ReceiptDate?) -> some View {
        Text(value == nil ? "Captured " + record.original.capturedAt.formatted(date: .abbreviated, time: .omitted) : PurchasePresentation.date(value))
            .font(.footnote.monospacedDigit())
            .foregroundStyle(.secondary)
    }

    private func noteExcerpt(_ note: String) -> String {
        let paragraph = note.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        let ranges = ReceiptSearchText.tokens(query, expand: false).compactMap { paragraph.range(of: $0, options: options) }
        let matchStart = ranges.map(\.lowerBound).min() ?? paragraph.startIndex
        let start = paragraph.index(matchStart, offsetBy: -28, limitedBy: paragraph.startIndex) ?? paragraph.startIndex
        let text = paragraph[start...]
        return (start == paragraph.startIndex ? "" : "…") + text.prefix(140) + (text.count > 140 ? "…" : "")
    }

    private func itemName(_ name: String) -> some View {
        highlighted(name, merchant: false)
            .font(.subheadline).foregroundStyle(.secondary).accessibilityLabel(name)
    }

    private func highlighted(_ name: String, merchant: Bool) -> Text {
        guard !query.isEmpty else { return Text(name) }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var title = AttributedString(name)
        if !term.isEmpty,
           let range = name.range(of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]),
           let span = Range(range, in: title) {
            title[span].font = merchant ? .headline : .subheadline.weight(.semibold)
            title[span].backgroundColor = .primary.opacity(0.09)
            title[span].foregroundColor = .primary
        }
        return Text(title)
    }
}

struct ReceiptSearchMatchLabel: View {
    let match: ReceiptSearchIndex.Match
    let record: ReceiptRecord
    private var item: ReceiptLine? { record.current.fields.items.first { $0.id == match.itemID } }
    private var evidenceTitle: String {
        switch match.basis {
        case .sku: "Matched code"
        case .originalSKU: "Original code"
        case .original, .rawText: "Original text"
        case .merchant: "Merchant name"
        case .corrected: "Matched text"
        case .note: "Receipt note"
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                PurchaseItemHeading(name: item?.paperName ?? match.title, code: item?.sku)
                if let amount = item?.amount {
                    Text(PurchasePresentation.price(amount)).font(.title2.weight(.semibold).monospacedDigit())
                }
                if match.originalOnly {
                    Label("Original text only", systemImage: "doc.text.magnifyingglass").font(.subheadline).foregroundStyle(.secondary)
                    Text(match.unparsed ? "This text is not linked to a current item." : "This item is no longer in the edited receipt.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if match.matchedText != (item?.paperName ?? match.title) || [.sku, .originalSKU, .original, .rawText].contains(match.basis) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(evidenceTitle).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Text(match.matchedText).font(.body).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.foregroundStyle(.primary)
    }
}

private struct ReceiptSearchContext: View {
    @Bindable var workspace: ReceiptWorkspace
    let match: ReceiptSearchIndex.Match
    @State private var details = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let record = workspace.selected {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(match.title).font(.subheadline.weight(.semibold))
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    if match.originalOnly { Text("Original text only").font(.caption).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { details = true } label: { Image(systemName: "info.circle").frame(width: 44, height: 44) }
                    .buttonStyle(.plain).accessibilityLabel("Match details").accessibilityIdentifier("searchMatchDetails")
                Button { workspace.searchMatch = nil } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Dismiss match")
            }
            .padding(.horizontal, 20)
            .accessibilityElement(children: .contain)
            .sheet(isPresented: $details) {
                NavigationStack {
                    ScrollView { ReceiptSearchMatchLabel(match: match, record: record).padding(24).frame(maxWidth: .infinity, alignment: .leading) }
                        .navigationTitle("Match details").navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { details = false } } }
                }
            }
        }
    }
}
