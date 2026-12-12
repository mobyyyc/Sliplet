import SwiftUI

struct PurchasePriceView: View {
    @Bindable var workspace: ReceiptWorkspace
    let first: PurchaseEndpoint
    let second: PurchaseEndpoint
    @State private var evidence = PurchasePriceEvidence()
    @State private var checked = false
    @State private var loaded = false
    @State private var editingVerification = false
    @State private var firstEvidenceExpanded = false
    @State private var secondEvidenceExpanded = false
    @State private var message: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if !workspace.active || workspace.privacyCovered {
                ContentUnavailableView("Wallet locked", systemImage: "lock")
            } else if let a = workspace.receipts.first(where: { $0.id == first.receiptID }),
                      let b = workspace.receipts.first(where: { $0.id == second.receiptID }),
                      let left = a.current.fields.items.first(where: { $0.id == first.lineID }),
                      let right = b.current.fields.items.first(where: { $0.id == second.lineID }) {
                let decision = PurchaseLinkEngine.decision(a, line: left.id, b, line: right.id)
                let saved = PurchasePriceComparison.savedEvidence(a, line: left.id, b, line: right.id)
                let comparison = Result { try PurchasePriceComparison.compare(a, line: left.id, b, line: right.id, evidence: evidence) }
                Form {
                    Section {
                        let sameName = left.paperName == right.paperName
                        if sameName {
                            PurchaseItemHeading(name: left.paperName, code: left.sku == right.sku ? left.sku : nil)
                        }
                        let pairLayout = typeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
                            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                        pairLayout {
                            overview("This purchase", record: a, item: left, showItem: !sameName, identifier: "firstPriceOverview")
                            overview("Other purchase", record: b, item: right, showItem: !sameName, identifier: "secondPriceOverview")
                        }.padding(.vertical, 4)
                    } header: { Text("Purchase overview") }
                    if let saved, let result = try? PurchasePriceComparison.compare(a, line: left.id, b, line: right.id, evidence: saved) {
                        Section("Saved comparison") {
                            resultDetails(result, identifier: "savedUnitPriceResult")
                        }
                    }
                    if let blocker = PurchasePriceComparison.priceBlocker(a, line: left, b, line: right) {
                        Section { Text(blocker).accessibilityIdentifier("priceUnavailable") }
                    } else if decision?.pack == .different || decision?.verdict == .differentProduct {
                        Section { Text("These purchases are marked as different.").accessibilityIdentifier("priceUnavailable") }
                    } else if decision?.pack != .same {
                        Section {
                            NavigationLink("Original for this purchase") { PurchaseOriginalView(workspace: workspace, receiptID: a.id) }
                            NavigationLink("Original for other purchase") { PurchaseOriginalView(workspace: workspace, receiptID: b.id) }
                            Button("Confirm same product and pack size") { save(a, b, value: nil, confirmingPair: true) }
                                .accessibilityIdentifier("confirmComparisonPair")
                        } header: {
                            Text("Same product and pack size?")
                        } footer: {
                            Text("Check both originals before comparing. Purchases appear in history automatically.")
                        }
                    } else if saved != nil && !editingVerification {
                        Section {
                            Button("Edit verification") { editingVerification = true }
                                .accessibilityIdentifier("editPriceEvidence")
                        }
                    } else {
                        if let saved {
                            Section {
                                Button("Cancel editing") {
                                    evidence = saved
                                    checked = false
                                    editingVerification = false
                                }.accessibilityIdentifier("cancelPriceEvidenceEdit")
                            }
                        }
                        Section("Price evidence") {
                            priceEvidence("This purchase", record: a, item: left,
                                          basis: $evidence.firstBasis, unit: $evidence.firstUnit,
                                          expanded: $firstEvidenceExpanded, prefix: "firstPrice")
                            priceEvidence("Other purchase", record: b, item: right,
                                          basis: $evidence.secondBasis, unit: $evidence.secondUnit,
                                          expanded: $secondEvidenceExpanded, prefix: "secondPrice")
                        }
                        Section {
                            Picker("Both row prices", selection: $evidence.tax) {
                                ForEach(PurchasePriceEvidence.Tax.allCases, id: \.self) { Text($0.title).tag($0) }
                            }.pickerStyle(.menu).accessibilityIdentifier("priceTaxBasis")
                            Button {
                                checked.toggle()
                            } label: {
                                Label(checked ? "Price details confirmed" : "Confirm price details",
                                      systemImage: checked ? "checkmark.circle.fill" : "circle")
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(checked ? .isSelected : [])
                            .accessibilityHint("Confirms both prices, units and tax basis against the originals")
                            .accessibilityIdentifier("priceEvidenceChecked")
                        } footer: {
                            Text("Confirm both prices, units and tax basis against the originals. Choose Each for identical packs. Use a weight or volume unit when shown on the receipt.")
                        }
                        Section("Comparison") {
                            switch comparison {
                            case .success(let result):
                                if saved == evidence {
                                    Text("These choices match the saved comparison.").font(.subheadline)
                                } else {
                                    if checked {
                                        resultDetails(result, identifier: "unitPriceResult")
                                    } else {
                                        Text("Check the originals to show the comparison.")
                                    }
                                    Button("Save price verification") { save(a, b, value: evidence) }
                                        .buttonStyle(ReceiptProminentStyle()).disabled(!checked)
                                        .accessibilityIdentifier("savePriceEvidence")
                                }
                            case .failure(let error):
                                Text(error.localizedDescription).accessibilityIdentifier("priceUnavailable")
                            }
                        }
                    }
                    if saved != nil || workspace.saving || message != nil {
                        Section {
                            if saved != nil {
                                Button("Clear price verification", role: .destructive) { save(a, b, value: nil) }
                                    .accessibilityIdentifier("clearPriceEvidence")
                            }
                            if workspace.saving { ProgressView("Saving verification") }
                            if let message { Text(message).font(.footnote) }
                        }
                    }
                    Section {
                        DisclosureGroup("How prices are compared") {
                            Text("Calculated unit prices divide the line total by the quantity. Separately listed discounts, fees and taxes are excluded. Discounts already included in the line total are reflected in the calculated price.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(workspace.saving)
                .onAppear {
                    guard !loaded else { return }
                    evidence = saved ?? PurchasePriceEvidence(firstBasis: (left.unitPrice?.minorUnits ?? 0) > 0 ? .printed : .calculated,
                        secondBasis: (right.unitPrice?.minorUnits ?? 0) > 0 ? .printed : .calculated,
                        firstUnit: .printed(left.unit), secondUnit: .printed(right.unit))
                    loaded = true
                }
                .onChange(of: evidence) { _, _ in checked = false; message = nil }
            } else { ContentUnavailableView("Purchase unavailable", systemImage: "doc.questionmark") }
        }.navigationTitle("Compare unit prices").navigationBarTitleDisplayMode(.inline)
            .labeledContentStyle(ReceiptAdaptiveLabeledContentStyle())
    }

    private func overview(_ title: String, record: ReceiptRecord, item: ReceiptLine, showItem: Bool, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if showItem { Text(item.paperName).font(.subheadline.weight(.medium)) }
            Text(record.current.fields.merchant ?? "Unknown merchant").font(.subheadline.weight(.medium))
            Text(PurchasePresentation.date(record.current.fields.purchaseDate))
                .font(.caption).foregroundStyle(.secondary)
            SlipPerforation().padding(.vertical, 3)
            if let price = PurchasePresentation.recordedUnitPrice(item), (item.unitPrice?.minorUnits ?? 0) > 0 {
                Text(price).font(.headline.monospacedDigit())
            } else {
                Text("Unit price not recorded").font(.subheadline).foregroundStyle(.secondary)
                if let amount = item.amount {
                    Text("Line total " + moneyText(amount)).font(.caption.monospacedDigit())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private func priceEvidence(_ title: String, record: ReceiptRecord, item: ReceiptLine,
                               basis: Binding<PurchasePriceEvidence.Basis>, unit: Binding<PurchasePriceEvidence.Unit>,
                               expanded: Binding<Bool>, prefix: String) -> some View {
        Button {
            expanded.wrappedValue.toggle()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                    Text(basis.wrappedValue.title + " · " + unit.wrappedValue.title)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: expanded.wrappedValue ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold)).accessibilityHidden(true)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityValue(expanded.wrappedValue ? "Expanded" : "Collapsed")
            .accessibilityIdentifier(prefix + "Details")
        if expanded.wrappedValue {
            choices(basis: basis, unit: unit, line: item, prefix: prefix)
            if record.current.fields.adjustments.contains(where: { $0.kind == .discount }) {
                Text("Separate discounts are excluded from this comparison.").font(.footnote)
            }
        }
        NavigationLink("Original for " + title.lowercased()) {
            PurchaseOriginalView(workspace: workspace, receiptID: record.id)
        }
    }

    private func resultDetails(_ result: PurchasePriceComparison.Result, identifier: String) -> some View {
        Group {
            Text(result.summary).font(.headline).accessibilityIdentifier(identifier)
            LabeledContent("This purchase", value: result.first.formatted)
            LabeledContent("Other purchase", value: result.second.formatted)
            Text(result.tax.title).font(.caption)
            if result.first.formatted.hasPrefix("≈") || result.second.formatted.hasPrefix("≈") {
                Text("≈ marks a rounded display price. The comparison uses exact values.").font(.footnote)
            }
        }
    }

    private func choices(basis: Binding<PurchasePriceEvidence.Basis>, unit: Binding<PurchasePriceEvidence.Unit>,
                         line: ReceiptLine, prefix: String) -> some View {
        Group {
            LabeledContent("Line total", value: line.amount.map(moneyText) ?? "Missing")
            LabeledContent("Printed unit price", value: line.unitPrice.map(moneyText) ?? "Missing")
            LabeledContent("Quantity", value: line.quantity.map { ExactInput.quantity($0) } ?? "Unknown")
            Picker("Price source", selection: basis) {
                ForEach(PurchasePriceEvidence.Basis.allCases, id: \.self) { Text($0.title).tag($0) }
            }.accessibilityIdentifier(prefix + "Basis")
            Picker("Price per", selection: unit) {
                ForEach(PurchasePriceEvidence.Unit.allCases, id: \.self) { Text($0.title).tag($0) }
            }.accessibilityIdentifier(prefix + "Unit")
        }
    }

    private func moneyText(_ amount: ReceiptMoney) -> String {
        "\(amount.currency.code) \(ExactInput.format(amount.minorUnits, scale: amount.currency.minorUnitScale))"
    }

    private func save(_ a: ReceiptRecord, _ b: ReceiptRecord, value: PurchasePriceEvidence?, confirmingPair: Bool = false) {
        Task {
            do {
                try await workspace.savePurchaseDecision(first: a, line: first.lineID, second: b, line: second.lineID,
                    verdict: .sameProduct, pack: .same, priceEvidence: value)
                checked = false
                editingVerification = false
                message = confirmingPair ? nil : (value == nil ? "Price verification cleared." : "Price verification saved.")
            } catch is CancellationError { }
            catch { message = error.localizedDescription }
        }
    }
}
