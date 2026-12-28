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
    var receiptPosition: UUID?
    var showingCopies = false
    let index = ReceiptOverviewIndex()

    init(month: String) {
        self.month = month
    }
}

@MainActor @Observable final class ReceiptOverviewIndex {
    var overview: ReceiptPurchaseOverview?
    var loadedRevision: Int?

    func load(records: [ReceiptRecord], revision: Int) async {
        guard loadedRevision != revision else { return }
        let computation = Task.detached(priority: .userInitiated) { [records] in
            ReceiptPurchaseOverview(records: records)
        }
        let result = await withTaskCancellationHandler {
            await computation.value
        } onCancel: {
            computation.cancel()
        }
        if !Task.isCancelled {
            overview = result
            loadedRevision = revision
        }
    }
}

extension View {
    func annualArchive(isPresented: Binding<Bool>, overview: ReceiptPurchaseOverview?,
                       initialYear: Int?, scopeTitle: String, showWalletMonth: @escaping (String) -> Void) -> some View {
        modifier(AnnualArchivePresentation(isPresented: isPresented, overview: overview,
                                           initialYear: initialYear, scopeTitle: scopeTitle, showWalletMonth: showWalletMonth))
    }
}

private struct AnnualArchivePresentation: ViewModifier {
    @Binding var isPresented: Bool
    let overview: ReceiptPurchaseOverview?
    let initialYear: Int?
    let scopeTitle: String
    let showWalletMonth: (String) -> Void
    @State private var walletMonth: String?

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $isPresented, onDismiss: {
            if let walletMonth {
                self.walletMonth = nil
                showWalletMonth(walletMonth)
            }
        }) {
            if let overview, !overview.years.isEmpty {
                ReceiptAnnualArchive(years: overview.years, initialYear: initialYear, scopeTitle: scopeTitle,
                                     summary: { key in
                    guard let month = overview.months[key] else { return [] }
                    return month.currencies.keys.sorted().compactMap { code in
                        guard let currency = month.currencies[code], currency.all.count > 0 else { return nil }
                        return currency.all.amount(currency: code)
                    }
                }, openWallet: { key in
                    walletMonth = key
                    isPresented = false
                }) {
                    isPresented = false
                }
            } else {
                ProgressView().onAppear { isPresented = false }
            }
        }
    }
}

struct ReceiptPurchaseOverviewView: View {
    let workspace: ReceiptWorkspace
    @State private var showingArchive = false
    let showWalletMonth: (String) -> Void
    @Bindable var navigation: ReceiptOverviewNavigation
    let records: [ReceiptRecord]
    let scopeTitle: String
    let revision: Int
    let openReceipt: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack(path: $navigation.path) {
            Group {
                if navigation.index.loadedRevision == revision, let overview = navigation.index.overview {
                    summary(overview)
                } else {
                    SlipLoading("Preparing purchase overview")
                }
            }
            .navigationTitle("Purchase overview")
            .navigationSubtitle(scopeTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("closePurchaseOverview")
                }
            }
            .navigationDestination(for: ReceiptOverviewNavigation.Destination.self) { destination in
                if navigation.index.loadedRevision == revision, let overview = navigation.index.overview {
                    drillDown(destination, overview: overview)
                } else {
                    SlipLoading("Loading receipts")
                        .navigationTitle(destination.title)
                }
            }
        }
        .annualArchive(isPresented: $showingArchive,
                       overview: navigation.index.loadedRevision == revision ? navigation.index.overview : nil,
                       initialYear: Int(navigation.month.prefix(4)), scopeTitle: scopeTitle, showWalletMonth: showWalletMonth)
        .task(id: revision) { await navigation.index.load(records: records, revision: revision) }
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
        let year = overview.years.first { $0.id == Int(navigation.month.prefix(4)) } ?? overview.years.first
        return List {
            if let year {
                Section {
                    Button { showingArchive = true } label: { AnnualOverviewCard(year: year) }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())
                        .accessibilityIdentifier("openAnnualArchive")
                }
            }
            Section { PurchaseOrganizationLink(workspace: workspace) }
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
                ContentUnavailableView("No receipts here", systemImage: "doc.text",
                                       description: Text("Go back to choose a different period or store."))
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

    private func receiptRow(_ entry: ReceiptPurchaseOverview.Entry) -> some View {
        Button { openReceipt(entry.id) } label: {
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

private struct AnnualOverviewCard: View {
    let year: ReceiptPurchaseOverview.Year
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Year in Receipts").font(.headline)
            Text("\(String(year.id)) · " + (year.total == 1 ? "1 receipt" : "\(year.total.formatted()) receipts"))
                .font(.subheadline).foregroundStyle(.black.opacity(0.65))
            Image(systemName: "chevron.right").font(.footnote.bold())
                .foregroundStyle(.white).frame(width: 30, height: 30)
                .background(.black, in: Circle()).padding(.top, 10)
                .accessibilityHidden(true)
        }
        .foregroundStyle(.black)
        .padding(18)
        .padding(.trailing, typeSize.isAccessibilitySize ? 0 : 118)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottomTrailing) {
            if !typeSize.isAccessibilitySize {
                Canvas { context, size in
                    for i in (0...8).reversed() {
                        var sheet = context
                        let lift = [0, 3, 9, 20, 44, 23, 14, 9, 6][i]
                        sheet.translateBy(x: CGFloat(i * 10), y: size.height - CGFloat(56 + lift + i * 2))
                        sheet.concatenate(CGAffineTransform(a: 1, b: 0.29, c: 0, d: 1, tx: 0, ty: 0))
                        let page = Path(CGRect(x: 0, y: 0, width: 76, height: 124))
                        sheet.drawLayer { layer in
                            layer.addFilter(.shadow(color: .brown.opacity(0.35), radius: 4, x: 3, y: 2))
                            layer.fill(page, with: .linearGradient(Gradient(colors: [i == 4 ? Color(red: 1, green: 0.78, blue: 0.46) : .white, .white, Color(red: 0.76, green: 0.69, blue: 0.6)]), startPoint: .zero, endPoint: CGPoint(x: 8, y: 87)))
                        }
                        if i == 4 {
                            sheet.fill(Path(CGRect(x: 0, y: 0, width: 76, height: 2)), with: .color(.orange))
                        }
                        sheet.fill(Path(CGRect(x: 5, y: 6, width: 12, height: 3)), with: .color(.black.opacity(0.55)))
                        for x in [52,54,57,58,61,64,66,69] {
                            sheet.fill(Path(CGRect(x: x, y: 5, width: 1, height: 6)), with: .color(.black.opacity(0.7)))
                        }
                    }
                }.frame(width: 134, height: 130).accessibilityHidden(true)
            }
        }
        .background(LinearGradient(colors: [Color(red: 0.96, green: 0.94, blue: 0.90), .white,
                                             Color(red: 0.78, green: 0.75, blue: 0.71)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .contentShape(Rectangle())
    }
}
