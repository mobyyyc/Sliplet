import SwiftUI

@MainActor @Observable final class ReceiptOverviewNavigation: Identifiable {
    enum Destination: Hashable {
        case month(String)
        case merchant(String, String)
        case needsReview
        case undated

        var title: String {
            switch self {
            case .month: "Receipts"
            case .merchant(_, let name): name
            case .needsReview: "Needs review"
            case .undated: "Date unavailable"
            }
        }
    }

    let id = UUID()
    var month: String
    var path: [Destination] = []
    var archiveReturn: ArchiveMonth?
    var archivePosition: UUID?
    var receiptPosition: UUID?
    var showingCopies = false
    var overview: ReceiptPurchaseOverview?
    var loadedRevision: Int?

    init(month: String) {
        self.month = month
    }
}

struct ReceiptPurchaseOverviewView: View {
    @State private var showingArchive = false
    @State private var selectedMonth: ArchiveMonth?
    @State private var pendingReceipt: UUID?
    @Namespace private var archiveTransition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var navigation: ReceiptOverviewNavigation
    let records: [ReceiptRecord]
    let revision: Int
    let openReceipt: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack(path: $navigation.path) {
            Group {
                if navigation.loadedRevision == revision, let overview = navigation.overview {
                    summary(overview)
                } else {
                    ProgressView("Preparing purchase overview")
                }
            }
            .navigationTitle("Purchase overview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if navigation.path.isEmpty, navigation.loadedRevision == revision,
                   navigation.overview?.years.isEmpty == false {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Year in Receipts", systemImage: "books.vertical.fill") { showingArchive = true }
                            .accessibilityIdentifier("openAnnualArchive")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("closePurchaseOverview")
                }
            }
            .navigationDestination(for: ReceiptOverviewNavigation.Destination.self) { destination in
                if navigation.loadedRevision == revision, let overview = navigation.overview {
                    drillDown(destination, overview: overview)
                } else {
                    ProgressView("Loading receipts")
                        .navigationTitle(destination.title)
                }
            }
        }
        .fullScreenCover(isPresented: $showingArchive, onDismiss: {
            if let pendingReceipt {
                self.pendingReceipt = nil
                openReceipt(pendingReceipt)
            } else {
                navigation.archiveReturn = nil
                navigation.archivePosition = nil
                selectedMonth = nil
            }
        }) {
            if navigation.loadedRevision == revision, let overview = navigation.overview, !overview.years.isEmpty {
                NavigationStack {
                    ReceiptAnnualArchive(years: overview.years, initialYear: Int(navigation.month.prefix(4)),
                                         restoring: navigation.archiveReturn, transition: archiveTransition,
                                         openMonth: { selectedMonth = $0 }) {
                        showingArchive = false
                    }
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(item: $selectedMonth) { selection in
                        let detail = archiveReceipts(selection, overview: overview)
                        if reduceMotion {
                            detail
                        } else {
                            detail.navigationTransition(.zoom(sourceID: "papers", in: archiveTransition))
                        }
                    }
                }
                .onChange(of: selectedMonth) { _, selection in
                    if selection == nil && pendingReceipt == nil {
                        navigation.archiveReturn = nil
                        navigation.archivePosition = nil
                    }
                }
            } else {
                ProgressView()
                    .onAppear { showingArchive = false }
            }
        }
        .task(id: revision) {
            defer {
                if !Task.isCancelled, let selection = navigation.archiveReturn,
                   navigation.overview?.years.contains(where: { $0.id == selection.year }) == true {
                    selectedMonth = selection
                    showingArchive = true
                }
            }
            guard navigation.loadedRevision != revision else { return }
            let computation = Task.detached(priority: .userInitiated) { [records] in
                ReceiptPurchaseOverview(records: records)
            }
            let result = await withTaskCancellationHandler {
                await computation.value
            } onCancel: {
                computation.cancel()
            }
            if !Task.isCancelled {
                navigation.overview = result
                navigation.loadedRevision = revision
            }
        }
        .onChange(of: navigation.path) { _, path in
            if path.isEmpty {
                navigation.receiptPosition = nil
                navigation.showingCopies = false
            }
        }
        .tint(.primary)
    }

    private func summary(_ overview: ReceiptPurchaseOverview) -> some View {
        let month = overview.months[navigation.month] ?? .init()
        return List {
            Section {
                monthPicker(overview.monthKeys)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                    .listRowBackground(Color.clear)
            }

            if month.currencies.isEmpty {
                Text("No reviewed receipts this month")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(Color.clear)
            }

            ForEach(month.currencies.keys.sorted(), id: \.self) { code in
                if let currency = month.currencies[code] {
                    Section {
                        NavigationLink(value: ReceiptOverviewNavigation.Destination.month(code)) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Net spending").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                                SpendingAmount(value: currency.all.amount(currency: code), code: code, prominent: true)
                                SlipPerforation().padding(.vertical, 5)
                                let stats = typeSize.isAccessibilitySize
                                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                    : AnyLayout(HStackLayout(spacing: 18))
                                stats {
                                    Label(receiptCount(currency.all.count), systemImage: "receipt")
                                    Label(currency.merchants.count == 1 ? "1 merchant" : "\(currency.merchants.count) merchants",
                                          systemImage: "storefront")
                                }
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 10)
                            .accessibilityElement(children: .combine)
                        }
                        .accessibilityHint("Shows the receipts included in this total")
                        .accessibilityIdentifier("purchaseOverviewTotal-" + code)
                    }
                    let shares = currency.merchantShares
                    Section("By merchant · \(code)") {
                        ForEach(currency.merchantsBySpending, id: \.self) { name in
                            if let merchant = currency.merchants[name] {
                                NavigationLink(value: ReceiptOverviewNavigation.Destination.merchant(code, name)) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        PurchaseAmountColumns(maximumTrailingFraction: typeSize.isAccessibilitySize ? 0.44 : 0.52) {
                                            Text(name).font(.body.weight(.medium))
                                                .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                                                .minimumScaleFactor(0.75)
                                                .accessibilityLabel(name)
                                            SpendingAmount(value: merchant.amount(currency: code), code: code)
                                        }
                                        HStack(spacing: 10) {
                                            Text(receiptCount(merchant.count))
                                            if let share = shares[name] {
                                                if !typeSize.isAccessibilitySize { SlipMeter(fraction: share) }
                                                else { Spacer(minLength: 0) }
                                                Text(share, format: .percent.precision(.fractionLength(0...1)))
                                                    .accessibilityLabel("\(share.formatted(.percent.precision(.fractionLength(0...1)))) of net spending")
                                            }
                                        }
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 5)
                                    .accessibilityElement(children: .combine)
                                }
                                .accessibilityHint("Shows the receipts for this merchant")
                                .accessibilityIdentifier("purchaseOverviewMerchant-" + code + "-" + name)
                            }
                        }
                    }
                }
            }

            if !month.needsReview.isEmpty || !overview.undated.isEmpty {
                Section("Excluded from totals") {
                    if !month.needsReview.isEmpty {
                        NavigationLink(value: ReceiptOverviewNavigation.Destination.needsReview) {
                            LabeledContent("Needs review", value: String(month.needsReview.count))
                        }.accessibilityIdentifier("purchaseOverviewNeedsReview")
                    }
                    if !overview.undated.isEmpty {
                        NavigationLink(value: ReceiptOverviewNavigation.Destination.undated) {
                            LabeledContent("Date unavailable", value: String(overview.undated.count))
                        }.accessibilityIdentifier("purchaseOverviewUndated")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(16)
    }

    private func monthPicker(_ months: [String]) -> some View {
        let title = ReceiptHistory.monthTitle(navigation.month)
        return Menu {
            Picker("Month", selection: $navigation.month) {
                ForEach(Set(months + [navigation.month]).sorted(by: >), id: \.self) { key in
                    Text(ReceiptHistory.monthTitle(key)).tag(key)
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(title).font(.title2.bold())
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(.primary.opacity(0.08), in: .circle)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Month")
        .accessibilityValue(title)
        .accessibilityIdentifier("purchaseOverviewMonth")
    }

    @ViewBuilder private func drillDown(_ destination: ReceiptOverviewNavigation.Destination, overview: ReceiptPurchaseOverview) -> some View {
        let month = overview.months[navigation.month]
        switch destination {
        case .month(let code):
            let summary = month?.currencies[code]?.all ?? .init()
            receiptList(summary.entries, copies: summary.copies, title: destination.title, period: true, amount: summary.amount(currency: code))
        case .merchant(let code, let name):
            let summary = month?.currencies[code]?.merchants[name] ?? .init()
            receiptList(summary.entries, copies: summary.copies, title: destination.title, period: true, amount: summary.amount(currency: code))
        case .needsReview:
            receiptList(month?.needsReview ?? [], title: destination.title, period: true)
        case .undated:
            receiptList(overview.undated, title: destination.title, period: false)
        }
    }

    private func receiptList(_ entries: [ReceiptPurchaseOverview.Entry], copies: [ReceiptPurchaseOverview.Entry] = [],
                             title: String, period: Bool, amount: String? = nil) -> some View {
        ScrollView {
            if entries.isEmpty {
                ContentUnavailableView("No receipts here", systemImage: "doc.text")
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    if period {
                        Text(ReceiptHistory.monthTitle(navigation.month)).font(.subheadline.weight(.medium))
                        .accessibilityIdentifier("purchaseOverviewDrillMonth")
                    }
                    if let amount {
                        Text(amount).font(.title2.weight(.semibold).monospacedDigit())
                            .accessibilityLabel("Net spending, \(amount)")
                    }
                    Text(receiptCount(entries.count)).font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
                .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 8)

                LazyVStack(spacing: 10) {
                    ForEach(entries, content: receiptRow)
                    if !copies.isEmpty {
                        Button {
                            navigation.showingCopies.toggle()
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(copies.count == 1 ? "1 duplicate copy" : "\(copies.count) duplicate copies")
                                        .font(.subheadline.weight(.medium))
                                    Text("Excluded from totals").font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: navigation.showingCopies ? "chevron.up" : "chevron.down")
                                    .font(.subheadline.weight(.semibold)).accessibilityHidden(true)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(navigation.showingCopies ? "Expanded" : "Collapsed")
                        .accessibilityIdentifier("purchaseOverviewCopies")
                        if navigation.showingCopies {
                            ForEach(copies, content: receiptRow)
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 20).padding(.bottom, 20)
            }
        }
        .scrollPosition(id: $navigation.receiptPosition, anchor: .top)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("purchaseOverviewReceiptList")
    }

    private func archiveReceipts(_ selection: ArchiveMonth, overview: ReceiptPurchaseOverview) -> some View {
        let currencies = overview.months[selection.key]?.currencies ?? [:]
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if currencies.isEmpty {
                    ContentUnavailableView("No receipts here", systemImage: "doc.text")
                }
                ForEach(currencies.keys.sorted(), id: \.self) { code in
                    if let summary = currencies[code]?.all, summary.count > 0 {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Net spending").font(.subheadline).foregroundStyle(.secondary)
                            SpendingAmount(value: summary.amount(currency: code), code: code, prominent: true)
                            Text(receiptCount(summary.count)).font(.footnote).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 10)
                        ForEach(summary.entries) { entry in
                            receiptRow(entry) {
                                navigation.archiveReturn = selection
                                pendingReceipt = entry.id
                                showingArchive = false
                            }
                        }
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .scrollPosition(id: $navigation.archivePosition, anchor: .top)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .navigationTitle(ReceiptHistory.monthTitle(selection.key))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("annualMonthReceipts")
    }

    private func receiptRow(_ entry: ReceiptPurchaseOverview.Entry) -> some View {
        receiptRow(entry) { openReceipt(entry.id) }
    }

    private func receiptRow(_ entry: ReceiptPurchaseOverview.Entry, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ReceiptSummary(record: entry.record, displayedTotal: entry.record.purchaseOverviewTotal)
                if entry.isDuplicate {
                    Text("Duplicate copy").font(.caption).foregroundStyle(.secondary)
                } else if let total = entry.record.purchaseOverviewTotal, total.minorUnits < 0, ReceiptCompletion.isComplete(entry.record) {
                    Text("Refund").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(SlipPress())
        .id(entry.id)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("purchaseOverviewReceipt-" + entry.id.uuidString)
    }

    private func receiptCount(_ count: Int) -> String {
        count == 1 ? "1 receipt" : "\(count) receipts"
    }
}

/// Keeps the full amount on one line while leaving room to identify the merchant at large text sizes.
struct PurchaseAmountColumns: Layout {
    var maximumTrailingFraction: CGFloat = 0.52
    private let spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
            ?? subviews.reduce(spacing) { $0 + $1.sizeThatFits(.unspecified).width }
        let row = measured(in: width, subviews: subviews)
        return CGSize(width: width, height: row.baseline + row.depth)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let row = measured(in: bounds.width, subviews: subviews)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY + row.baseline - row.nameBaseline),
                          anchor: .topLeading, proposal: row.name)
        subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.minY + row.baseline - row.amountBaseline),
                          anchor: .topTrailing, proposal: row.amount)
    }

    private func measured(in width: CGFloat, subviews: Subviews) -> (
        name: ProposedViewSize, amount: ProposedViewSize, nameBaseline: CGFloat, amountBaseline: CGFloat,
        baseline: CGFloat, depth: CGFloat
    ) {
        let available = max(0, width - spacing)
        let amountWidth = min(subviews[1].sizeThatFits(.unspecified).width, available * maximumTrailingFraction)
        let name = ProposedViewSize(width: available - amountWidth, height: nil)
        let amount = ProposedViewSize(width: amountWidth, height: nil)
        let nameSize = subviews[0].dimensions(in: name)
        let amountSize = subviews[1].dimensions(in: amount)
        let nameBaseline = nameSize[VerticalAlignment.firstTextBaseline]
        let amountBaseline = amountSize[VerticalAlignment.firstTextBaseline]
        return (name, amount, nameBaseline, amountBaseline, max(nameBaseline, amountBaseline),
                max(nameSize.height - nameBaseline, amountSize.height - amountBaseline))
    }
}
