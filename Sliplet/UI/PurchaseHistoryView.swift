import SwiftUI

struct PurchaseHistoryView: View {
    @Bindable var workspace: ReceiptWorkspace
    let endpoint: PurchaseEndpoint
    @State private var managing = false

    var body: some View {
        Group {
            if !workspace.active || workspace.privacyCovered {
                ContentUnavailableView("Wallet locked", systemImage: "lock")
            } else if let record = workspace.receipts.first(where: { $0.id == endpoint.receiptID }),
                      let item = record.current.fields.items.first(where: { $0.id == endpoint.lineID }) {
                let current = PurchaseHistoryEntry(record: record, line: item)
                let entries = PurchaseHistoryEntry.entries(for: endpoint, in: workspace.receipts)
                let summary = PurchaseHistorySummary(current: current, entries: entries)
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            NavigationLink {
                                PurchaseReceiptView(workspace: workspace, purchase: current.id)
                            } label: {
                                Label("This purchase", systemImage: "doc.text")
                                    .font(.footnote.weight(.semibold))
                                    .receiptPaperSecondaryInk()
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("historyCurrentReceipt")
                            SlipPerforation()
                            PurchaseHistoryRow(purchase: current, emphasized: true)
                                .accessibilityElement(children: .contain)
                                .accessibilityIdentifier("currentHistoryPurchase")
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                        .padding(.bottom, 19)
                        .background { ReceiptPaperBackground(castsShadow: false) }
                        .receiptPaperStyle()
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        if !entries.isEmpty {
                            NavigationLink {
                                PurchaseComparisonPicker(workspace: workspace, endpoint: endpoint)
                            } label: {
                                Label {
                                    Text("Compare prices")
                                        .lineLimit(2)
                                        .minimumScaleFactor(0.75)
                                } icon: {
                                    Image(systemName: "arrow.left.arrow.right")
                                }
                                .frame(minHeight: 44)
                            }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .accessibilityIdentifier("compareUnitPrices")
                        }
                    } header: {
                        PurchaseItemHeading(name: item.paperName, code: item.sku)
                            .foregroundStyle(Color(uiColor: .label))
                            .padding(.bottom, 4)
                            .textCase(nil)
                    }
                    if entries.isEmpty {
                        ContentUnavailableView("No other purchases found", systemImage: "clock",
                            description: Text("The store may have printed a different name. Search your receipts to link a purchase manually."))
                            .listRowBackground(Color.clear)
                    } else {
                        Section {
                            ForEach(entries) { entry in
                                NavigationLink {
                                    PurchaseReceiptView(workspace: workspace, purchase: entry.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        if entry.line.description != current.line.description {
                                            Text(entry.line.description ?? entry.line.paperName).font(.subheadline.weight(.medium))
                                        }
                                        PurchaseHistoryRow(purchase: entry, comparisonSaved: entry.hasSavedComparison(with: current))
                                        if !summary.confirmed.isEmpty {
                                            Text(summary.confirmed.contains(entry.id) ? "Confirmed" : "Suggested")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .accessibilityIdentifier("purchaseHistoryEntry-" + entry.line.id.uuidString)
                            }
                        } header: {
                            if summary.confirmed.isEmpty {
                                Label("Suggested matches", systemImage: "clock.arrow.circlepath")
                            } else {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(summary.occasions) confirmed purchases").font(.headline).foregroundStyle(.primary)
                                        .accessibilityIdentifier("confirmedPurchaseCount")
                                    if let last = summary.lastDate {
                                        Text("Last dated purchase · " + PurchasePresentation.date(last))
                                    }
                                    if summary.undated > 0 { Text("Undated receipts · \(summary.undated)") }
                                }.textCase(nil)
                            }
                        }
                    }
                    if !summary.comparisons.isEmpty {
                        Section("Recent verified unit prices") {
                            ForEach(summary.comparisons) { pair in
                                NavigationLink {
                                    PurchasePriceView(workspace: workspace, first: pair.newer.id, second: pair.older.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(pair.prices.tax.title).font(.caption).foregroundStyle(.secondary)
                                        price(pair.newer, pair.prices.first)
                                        price(pair.older, pair.prices.second)
                                    }
                                }
                            }
                        }
                    }
                    Section {
                        if current.isPurchase {
                            Button { managing = true } label: {
                                Label(entries.isEmpty ? "Find a purchase" : "Manage matches", systemImage: "link")
                            }.accessibilityIdentifier("managePurchaseMatches")
                        }
                        if entries.count <= 1 { PurchaseOrganizationLink(workspace: workspace) }
                    }
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(18)
                .scrollEdgeEffectStyle(.soft, for: .vertical)
                .accessibilityIdentifier("purchaseHistory")
                .sheet(isPresented: $managing) {
                    PurchaseMatchEditor(workspace: workspace, current: current)
                }
            } else {
                ContentUnavailableView("Item unavailable", systemImage: "doc.questionmark")
            }
        }
        .onChange(of: workspace.privacyCovered || !workspace.active) { _, locked in
            if locked { managing = false }
        }
        .navigationTitle("Purchase history")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func price(_ entry: PurchaseHistoryEntry, _ rate: PurchasePriceComparison.Rate) -> some View {
        LabeledContent(PurchasePresentation.date(entry.record.current.fields.purchaseDate), value: rate.formatted)
            .font(.subheadline.monospacedDigit())
    }
}

private struct PurchaseComparisonPicker: View {
    @Bindable var workspace: ReceiptWorkspace
    let endpoint: PurchaseEndpoint

    var body: some View {
        Group {
            if !workspace.active || workspace.privacyCovered {
                ContentUnavailableView("Wallet locked", systemImage: "lock")
            } else if let record = workspace.receipts.first(where: { $0.id == endpoint.receiptID }),
                      let line = record.current.fields.items.first(where: { $0.id == endpoint.lineID }) {
                let current = PurchaseHistoryEntry(record: record, line: line)
                let entries = PurchaseHistoryEntry.entries(for: endpoint, in: workspace.receipts)
                if entries.isEmpty {
                    ContentUnavailableView("No other purchases found", systemImage: "clock")
                } else {
                    List {
                        Section("Choose a purchase") {
                            ForEach(entries) { entry in
                                if let reason = entry.comparisonBlocker(with: current) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        PurchaseHistoryRow(purchase: entry)
                                        Text(reason).font(.footnote).foregroundStyle(.secondary)
                                    }
                                    .padding(.bottom, 5)
                                    .accessibilityElement(children: .combine)
                                    .accessibilityIdentifier("historyUnavailableComparison-" + entry.line.id.uuidString)
                                } else {
                                    NavigationLink {
                                        PurchasePriceView(workspace: workspace, first: endpoint, second: entry.id)
                                    } label: {
                                        PurchaseHistoryRow(purchase: entry, comparisonSaved: entry.hasSavedComparison(with: current))
                                    }
                                    .accessibilityIdentifier("historyComparePurchase-" + entry.line.id.uuidString)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollEdgeEffectStyle(.soft, for: .vertical)
                }
            } else {
                ContentUnavailableView("Item unavailable", systemImage: "doc.questionmark")
            }
        }
        .navigationTitle("Compare prices")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension PurchaseHistoryEntry {
    func comparisonBlocker(with current: Self) -> String? {
        if let decision = PurchaseLinkEngine.decision(current.record, line: current.line.id, record, line: line.id),
           decision.pack == .different || decision.verdict == .differentProduct {
            return "These purchases are marked as different."
        }
        return PurchasePriceComparison.priceBlocker(current.record, line: current.line, record, line: line)
    }

    func hasSavedComparison(with current: Self) -> Bool {
        guard let evidence = PurchasePriceComparison.savedEvidence(current.record, line: current.line.id, record, line: line.id) else {
            return false
        }
        return (try? PurchasePriceComparison.compare(current.record, line: current.line.id, record, line: line.id, evidence: evidence)) != nil
    }
}

private struct PurchaseHistoryRow: View {
    let purchase: PurchaseHistoryEntry
    var emphasized = false
    var comparisonSaved = false

    var body: some View {
        let record = purchase.record
        let line = purchase.line
        let merchant = record.current.fields.merchant ?? "Unknown merchant"
        return PurchaseAmountColumns {
            VStack(alignment: .leading, spacing: 4) {
                Text(merchant)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                    .minimumScaleFactor(0.70)
                    .accessibilityLabel(merchant)
                    .accessibilityIdentifier("historyPurchaseMerchant")
                Text(PurchasePresentation.date(record.current.fields.purchaseDate))
                    .font(.footnote).receiptPaperSecondaryInk()
                if !ReceiptCompletion.isComplete(record) {
                    Text("Needs review").font(.caption).foregroundStyle(.secondary)
                }
                if comparisonSaved {
                    Label("Comparison saved", systemImage: "checkmark.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 4) {
                if let amount = line.amount {
                    let price = PurchasePresentation.price(amount)
                    Text(price)
                        .font((emphasized ? Font.title3 : .headline).weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.45)
                        .accessibilityLabel("Line total, " + price)
                } else {
                    Text("Line total unavailable").font(.footnote).receiptPaperSecondaryInk()
                }
                if let rate = PurchasePresentation.recordedUnitPrice(line) {
                    Text(rate).font(.footnote.monospacedDigit()).receiptPaperSecondaryInk()
                        .lineLimit(2)
                        .minimumScaleFactor(0.70)
                        .accessibilityLabel(rate.hasPrefix("Unit price") ? rate : "Unit price, " + rate)
                        .accessibilityIdentifier("historyRecordedUnitPrice")
                }
            }
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.primary)
        .padding(.vertical, 5)
        .frame(minHeight: 44)
    }
}

struct PurchaseItemHeading: View {
    let name: String
    let code: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            if let code = code?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty {
                Text(code).font(.footnote.monospaced()).tracking(0.5).foregroundStyle(.secondary)
                    .accessibilityLabel("Item code \(code)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum PurchasePresentation {
    static func date(_ value: ReceiptDate?, locale: Locale = .current) -> String {
        guard let value,
              let date = ReceiptDateSelection.calendar().date(from: DateComponents(
                year: value.year, month: value.month, day: value.day, hour: 12))
        else { return "Date unavailable" }
        return date.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
    }

    static func recordedUnitPrice(_ line: ReceiptLine) -> String? {
        guard let value = line.unitPrice else { return nil }
        let unit = line.unit?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        return unit == nil ? "Unit price " + price(value) : price(value) + " / " + line.paperPriceUnit
    }

    static func price(_ value: ReceiptMoney) -> String {
        let amount = Decimal(value.minorUnits) / pow(Decimal(10), Int(value.currency.minorUnitScale))
        return amount.formatted(.currency(code: value.currency.code).presentation(.isoCode)
            .precision(.fractionLength(Int(value.currency.minorUnitScale))))
    }
}

struct PurchaseReceiptView: View {
    @Bindable var workspace: ReceiptWorkspace
    let receiptID: UUID
    let lineID: UUID?
    @State private var positioned = false
    @State private var sharingReceipt = false

    init(workspace: ReceiptWorkspace, purchase: PurchaseEndpoint) {
        self.init(workspace: workspace, receiptID: purchase.receiptID, lineID: purchase.lineID)
    }

    init(workspace: ReceiptWorkspace, receiptID: UUID, lineID: UUID? = nil) {
        self.workspace = workspace
        self.receiptID = receiptID
        self.lineID = lineID
    }

    var body: some View {
        Group {
            if !workspace.active || workspace.privacyCovered {
                ContentUnavailableView("Wallet locked", systemImage: "lock")
            } else if let record = workspace.receipts.first(where: { $0.id == receiptID }),
                      lineID.map({ id in record.current.fields.items.contains { $0.id == id } }) ?? true {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if record.isArchived { Label("Archived", systemImage: "archivebox") }
                            if !ReceiptCompletion.isComplete(record) { Label("Needs review", systemImage: "exclamationmark.circle") }
                            ReceiptPaper(fields: record.current.fields, reviewed: ReceiptCompletion.isComplete(record),
                                         taxedMarkers: record.original.paperTaxedMarkers, highlightedLineID: lineID)
                        }
                        .padding(.horizontal, 30)
                        .padding(.vertical, 24)
                    }
                    .scrollClipDisabled()
                    .scrollEdgeEffectStyle(.soft, for: .vertical)
                    .accessibilityIdentifier("purchaseReceipt")
                    .onAppear {
                        guard let lineID, !positioned else { return }
                        positioned = true
                        proxy.scrollTo(lineID, anchor: .center)
                    }
                }
                .background { AtmosphericBackground().ignoresSafeArea() }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink("Original") { PurchaseOriginalView(workspace: workspace, receiptID: record.id) }
                            .accessibilityIdentifier("historyReceiptOriginal")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        ReceiptShareButton(identifier: "historyOpenReceiptShare") { sharingReceipt = true }
                    }
                }
                .sheet(isPresented: $sharingReceipt) {
                    ReceiptShareView(workspace: workspace, receiptID: receiptID)
                }
            } else {
                ContentUnavailableView("Receipt unavailable", systemImage: "doc.questionmark")
            }
        }
        .navigationTitle("Receipt")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PurchaseOriginalView: View {
    @Bindable var workspace: ReceiptWorkspace
    let receiptID: UUID
    @State private var image: ReceiptImage?
    @State private var failed = false
    @State private var zoomTarget = UUID()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Group {
            if !workspace.active || workspace.privacyCovered {
                ContentUnavailableView("Original locked", systemImage: "lock")
            } else if let pdf = image?.pdfBytes {
                ReceiptOriginalPDF(bytes: pdf)
            } else if let image {
                VStack {
                    ZoomReceiptImage(bytes: image.bytes, boxes: [], reduceMotion: reduceMotion,
                                     zoomTarget: zoomTarget, rasterID: "purchaseOriginalRaster")
                    ReceiptSourceZoomControls(target: zoomTarget, prefix: "purchaseOriginal").padding()
                }
            } else if failed {
                ContentUnavailableView("Original unavailable", systemImage: "doc.questionmark")
            } else { ProgressView("Loading original") }
        }
        .navigationTitle("Original").navigationBarTitleDisplayMode(.inline)
        .task(id: workspace.active && !workspace.privacyCovered ? workspace.sessionID : nil) {
            image = nil
            failed = false
            guard workspace.active, !workspace.privacyCovered else { return }
            do {
                let original = try await workspace.purchaseOriginal(id: receiptID)
                try Task.checkCancellation()
                image = original
            } catch is CancellationError { }
            catch { if !Task.isCancelled { failed = true } }
        }
        .onDisappear { image = nil }
    }
}
