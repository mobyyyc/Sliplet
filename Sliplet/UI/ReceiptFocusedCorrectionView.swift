import SwiftUI

/// A transactional correction. The working copy never reaches the receipt until Apply is tapped.
struct ReceiptFocusedCorrectionView: View {
    @Bindable var workspace: ReceiptWorkspace
    let check: ReceiptReviewGuidance
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dynamicTypeSize) private var systemTypeSize
    private var effectiveTypeSize: DynamicTypeSize {
        #if DEBUG
        SyntheticNativePreview.enabled && ProcessInfo.processInfo.arguments.contains("--t05-large-text") ? .accessibility5 : systemTypeSize
        #else
        systemTypeSize
        #endif
    }
    private var reduceMotion: Bool { ReceiptAccessibility.reduceMotion(systemReduceMotion) }
    @State private var input: ReceiptReviewDraft
    @State private var lineID: UUID?
    @State private var sourceIndex = 0
    @State private var previewID: Int?
    private let reviewOptions: [ReceiptReviewOption]
    @State private var showReadText = false
    @State private var editingSavedLine = false
    @State private var shoppingPurchase: PurchaseEndpoint?
    @State private var expanded = false
    @State private var rereading = false
    @State private var zoomTarget = UUID()
    @State private var expandedZoomTarget = UUID()
    @State private var groupChecked = false
    @State private var purchaseDate: Date
    @State private var error: String?
    @State private var sourceRaster: CGImage?

    private var keyboardEvidence: some View {
        Group {
            if workspace.active, !workspace.privacyCovered, let sourceRaster,
               let rect = ReceiptSourceGeometry.focus(boxes: boxes, size: CGSize(width: sourceRaster.width, height: sourceRaster.height)),
               let crop = sourceRaster.cropping(to: rect.integral) {
                Button { editing = nil; expanded = true } label: {
                    Image(decorative: crop, scale: 1)
                        .resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 54)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("View original around this field")
                .accessibilityIdentifier("keyboardEvidence")
            } else { Spacer() }
        }
    }

    @FocusState private var editing: String?
    private var nextField: String? {
        switch editing {
        case "subtotal": return "total"
        case "lineName": return "lineAmount"
        case "lineAmount": return input.lines.first(where: { $0.id == lineID })?.kind == "purchase" ? "quantity" : nil
        case "quantity": return "unit"
        case "unit": return "unitPrice"
        default: return nil
        }
    }
    private let baseline: ReceiptReviewDraft
    private let resolvingMerchant: Bool
    private let suggestedHeadingID: UUID?
    private let merchantHeadings: [ReceiptOCRLine]
    private let detailLine: ReceiptWorkspace.DetailLine?
    private var browsingSavedPurchase: Bool {
        guard let detailLine else { return false }
        return !editingSavedLine && baseline.lines.contains { $0.id == detailLine.id }
    }
    private var baselineIsCurrent: Bool {
        if let detailLine { return workspace.selected?.current.id == detailLine.revision && workspace.flow == .detail }
        return workspace.draft == baseline
    }
    init(workspace: ReceiptWorkspace, check: ReceiptReviewGuidance, detailLine: ReceiptWorkspace.DetailLine? = nil) {
        self.detailLine = detailLine
        self.workspace = workspace; self.check = check; baseline = detailLine?.input ?? workspace.draft
        resolvingMerchant = check.target == .receipt && baseline.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        suggestedHeadingID = resolvingMerchant ? workspace.extraction?.suggestedMerchantHeading?.id : nil
        merchantHeadings = resolvingMerchant ? ReceiptParser.merchantHeadingCandidates(from: workspace.extraction?.rawOCR ?? []) : []
        let fields: Set<ReceiptReviewOption.Field>
        switch check.target {
        case .date: fields = [.date]
        case .total, .subtotal: fields = [.subtotal,.total]
        default: fields = []
        }
        let raw = workspace.extraction?.rawOCR ?? []
        let occupied = Set(baseline.lines.flatMap(\.sourceLineIDs))
        let positioned = Set(raw.compactMap { $0.boundingBox == nil ? nil : $0.id })
        reviewOptions = ReceiptReviewOption.build(raw, fields: fields, occupied: occupied)
            .filter { positioned.isSuperset(of: $0.sources) }
        _input = State(initialValue: baseline)
        if case .line(let id) = check.target { _lineID = State(initialValue: id) }
        _purchaseDate = State(initialValue: ReceiptDateSelection.date(baseline.date) ?? Date())
    }
    private var sources: [ReceiptOCRLine] {
        let ids = Set(check.sourceLineIDs + merchantHeadings.map(\.id))
        return (workspace.extraction?.rawOCR ?? []).filter { ids.contains($0.id) }
    }
    private var currentSource: ReceiptOCRLine? { sources.indices.contains(sourceIndex) ? sources[sourceIndex] : nil }
    private var isSourceGroup: Bool { if case .source = check.target { return sources.count > 1 }; return false }
    private var currentAssistance: ReceiptAssistedReading? {
        input.assistedReadings?.last { rereadFields.contains($0.field) && (!$0.field.needsLine || $0.lineID == lineID)
            && input.assistedValue(field: $0.field, lineID: $0.lineID) == $0.value }
    }
    private var boxes: [ReceiptOCRBox] {
        if let preview {
            return (workspace.extraction?.rawOCR ?? []).filter { preview.sources.contains($0.id) }.compactMap(\.boundingBox)
        }
        if let assistance = currentAssistance { return [assistance.region] }
        if let selected = merchantHeadings.first(where: { merchantText($0) == input.merchant }), let box = selected.boundingBox {
            return [box]
        }
        if case .source = check.target { return currentSource?.boundingBox.map { [$0] } ?? [] }
        return sources.compactMap(\.boundingBox)
    }
    private func field(_ key: WritableKeyPath<ReceiptReviewDraft, String>) -> Binding<String> {
        Binding(get: { input[keyPath: key] }, set: { input[keyPath: key] = $0 })
    }
    private func lineField(_ key: WritableKeyPath<EditableReceiptLine, String>) -> Binding<String> {
        Binding(get: { input.lines.first { $0.id == lineID }?[keyPath: key] ?? "" }, set: { value in
            if let i = input.lines.firstIndex(where: { $0.id == lineID }) { input.lines[i][keyPath: key] = value }
        })
    }
    var body: some View {
        NavigationStack {
            Form {
                if detailLine == nil && !resolvingMerchant { Section { Text(check.message).font(.footnote) } }
                if browsingSavedPurchase, let detailLine, let selected = workspace.selected {
                    savedLineOverview(detailLine, receipt: selected)
                }

                if !browsingSavedPurchase {
                    if case .source = check.target {
                        Section {
                            Picker("Existing line", selection: $lineID) {
                                Text("Choose a line").tag(UUID?.none)
                                ForEach(input.lines) { line in Text(line.name.nilIfEmpty ?? "Unnamed line").tag(Optional(line.id)) }
                            }.accessibilityIdentifier("focusedExistingLine")
                            Button("Add purchase from this row", systemImage: "plus") {
                                var line = EditableReceiptLine.blank()
                                line.sourceLineIDs = currentSource.map { [$0.id] } ?? []
                                input.lines.append(line); lineID = line.id
                            }.accessibilityIdentifier("focusedAddPurchase")
                            if lineID != nil, let source = currentSource {
                                Button("Link this row to selected line") {
                                    if let i = input.lines.firstIndex(where: { $0.id == lineID }), !input.lines[i].sourceLineIDs.contains(source.id) {
                                        input.lines[i].sourceLineIDs.append(source.id)
                                    }
                                }.accessibilityIdentifier("focusedLinkRow")
                            }
                        } header: { Text("Missing or wrapped line") }
                    }

                    if detailLine == nil && !resolvingMerchant { originalComparison }
                    switch check.target {
                    case .receipt, .currency:
                        Section {
                            if check.target == .receipt {
                                TextField("Merchant", text: field(\.merchant)).focused($editing, equals: "merchant").accessibilityIdentifier("focusedMerchant")
                            }
                            if !resolvingMerchant || ExactInput.currency(baseline.currency) == nil {
                                Picker("Currency", selection: field(\.currency)) {
                                    Text("Choose currency").tag("")
                                    ForEach(ExactInput.currencies.keys.sorted(), id: \.self) { Text($0).tag($0) }
                                }
                                if let context = input.currencyContextMessage { Text(context).font(.footnote).foregroundStyle(.secondary) }
                            }
                        } header: { Text(check.target == .currency ? "Currency" : resolvingMerchant ? "Merchant name" : "Receipt details") }
                        if !merchantHeadings.isEmpty { merchantHeadingChoices }
                    case .date:
                        Section {
                            Text(input.date.isEmpty ? String(localized: "Date not confirmed") : String(localized: "Current: \(input.date)"))
                            DatePicker("Printed purchase date", selection: $purchaseDate, displayedComponents: .date)
                                .environment(\.calendar, ReceiptDateSelection.calendar())
                            Button("Use selected date") { input.date = ReceiptDateSelection.text(purchaseDate) }.accessibilityIdentifier("focusedUseDate")
                            Button("Leave date unknown") { input.date = "" }
                        }
                    case .subtotal, .total:
                        Section {
                            LabeledContent("Printed subtotal") { TextField("Missing", text: field(\.subtotal)).keyboardType(.numbersAndPunctuation).focused($editing, equals: "subtotal").accessibilityIdentifier("focusedSubtotal") }
                            if input.subtotal.isEmpty { Toggle("Subtotal is not printed", isOn: $input.subtotalNotPrinted).tint(.green) }
                            LabeledContent("Printed total") { TextField("Missing", text: field(\.total)).keyboardType(.numbersAndPunctuation).focused($editing, equals: "total").accessibilityIdentifier("focusedTotal") }
                            if let difference = input.reconciliation.difference {
                                Text("Difference: " + ExactInput.format(difference, scale: ExactInput.currency(input.currency)?.minorUnitScale ?? 2))
                            }
                            Text("For a difference, check purchases and adjustments in the full review. Do not change a correct total just to make it match.").font(.footnote)
                        } header: { Text("Printed totals") }
                    case .line, .source:
                        if lineID != nil {
                            Section {
                                TextField("Item name", text: lineField(\.name), axis: .vertical).focused($editing, equals: "lineName").accessibilityIdentifier("focusedLineName")
                                LabeledContent("Price") { TextField("Missing", text: lineField(\.amount)).keyboardType(.numbersAndPunctuation).focused($editing, equals: "lineAmount").accessibilityIdentifier("focusedLineAmount") }
                                Picker("Type", selection: lineField(\.kind)) {
                                    ForEach(["purchase", "discount", "tax", "deposit", "tip", "other"], id: \.self) { Text($0.capitalized).tag($0) }
                                }
                                if let index = input.lines.firstIndex(where: { $0.id == lineID }), input.lines[index].kind == "discount" {
                                    ReceiptDiscountScopePicker(lines: input.lines, selection: $input.lines[index].discountScope)
                                }
                                if let index = input.lines.firstIndex(where: { $0.id == lineID }), input.lines[index].kind == "purchase" {
                                    LabeledContent("Quantity") { TextField("1 (default)", text: lineField(\.quantity)).keyboardType(.decimalPad).focused($editing, equals: "quantity").accessibilityIdentifier("focusedQuantity") }
                                    if let sku = input.lines[index].sku { LabeledContent("SKU", value: sku) }
                                    if let marker = input.lines[index].taxMarker { LabeledContent("Printed tax marker", value: marker) }
                                    LabeledContent("Unit") {
                                        TextField("", text: Binding(get: { input.lines[index].unit ?? "" }, set: { input.lines[index].unit = $0.nilIfEmpty }), prompt: Text("Unknown"))
                                            .focused($editing, equals: "unit").accessibilityIdentifier("focusedUnit")
                                    }
                                    LabeledContent("Unit price") {
                                        TextField("", text: Binding(get: { input.lines[index].editableUnitPrice }, set: { input.lines[index].unitPriceText = $0 }), prompt: Text("Unknown"))
                                            .keyboardType(.numbersAndPunctuation).focused($editing, equals: "unitPrice")
                                            .accessibilityIdentifier("focusedUnitPrice")
                                    }
                                    Text("Use the printed line total. Enter a quantity only if it appears on the receipt.").font(.footnote)
                                } else if let rate = input.lines.first(where: { $0.id == lineID })?.rate {
                                    LabeledContent("Printed rate", value: ExactInput.quantity(rate))
                                }
                            } header: { Text(detailLine == nil ? "Receipt line" : "Details") }
                        }
                    }
                    if detailLine != nil || resolvingMerchant { originalComparison }
                    if let assistance = currentAssistance {
                        Section("Reread used for this value") {
                            LabeledContent(assistance.field.title, value: assistance.value)
                            Text("The highlight shows the area you reread. Initial OCR remains unchanged.").font(.footnote)
                        }.accessibilityIdentifier("focusedRereadEvidence")
                    }
                    if let currentSource {
                        Section {
                            DisclosureGroup("Initial read text", isExpanded: $showReadText) {
                                if case .source = check.target {
                                    Text(currentSource.text).font(.callout).textSelection(.enabled)
                                } else {
                                    ForEach(sources) { source in Text(source.text).font(.callout).textSelection(.enabled) }
                                }
                            }.accessibilityIdentifier("focusedReadText")
                        }
                    }
                    Section {
                        if isSourceGroup {
                            Toggle("I checked all \(sources.count) source rows", isOn: $groupChecked).tint(.green).accessibilityIdentifier("focusedGroupChecked")
                        }
                        if let error { Label(error, systemImage: "exclamationmark.circle").accessibilityIdentifier("focusedError") }
                        if detailLine != nil {
                            Text("Saving a changed line marks this receipt as a draft for review.").font(.footnote)
                            if let message = workspace.errorMessage { Text(message).font(.footnote) }
                        } else { Text("Apply keeps these edits in the receipt draft. Fill in the required fields and match the printed total before finishing.").font(.footnote) }
                    }
                }
            }.scrollDismissesKeyboard(.interactively).scrollEdgeEffectStyle(.soft, for: .vertical)
                .contentMargins(.bottom, 28, for: .scrollContent)
                .accessibilityIdentifier("focusedCorrectionForm")
                .submitLabel(nextField == nil ? .done : .next)
                .onSubmit { editing = nextField }
                .navigationTitle(resolvingMerchant ? "Merchant" : detailLine == nil ? check.title : (editingSavedLine ? "Edit line" : "Line details"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !browsingSavedPurchase {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { editing = nil; dismiss() }
                                .disabled(workspace.saving).accessibilityIdentifier("cancelFocusedCorrection")
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(detailLine != nil ? (input == baseline ? "Done" : "Save draft") : (check.requiresCorrection || input != baseline ? "Apply" : "Checked")) { apply() }
                            .disabled(workspace.saving || !workspace.active || workspace.privacyCovered || workspace.image == nil
                                      || (resolvingMerchant && input.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                      || (isSourceGroup && !groupChecked && input == baseline))
                            .accessibilityIdentifier("applyFocusedCorrection")
                    }
                }
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    if editing != nil {
                        HStack {
                            keyboardEvidence
                            if let nextField {
                                Button { editing = nextField } label: {
                                    Image(systemName: "chevron.down")
                                }
                                .accessibilityLabel("Next field")
                                .accessibilityIdentifier("focusedKeyboardNext")
                                .buttonStyle(ReceiptSecondaryStyle(circular: true))
                            }
                            Button("Done") { editing = nil }
                                .buttonStyle(ReceiptSecondaryStyle())
                                .accessibilityIdentifier("focusedKeyboardDone")
                        }
                            .modifier(ReceiptActionBarLayout())
                    }
                }
                .sheet(item: $shoppingPurchase) { purchase in
                    if workspace.active && !workspace.privacyCovered {
                        ShoppingListView(workspace: workspace, adding: purchase)
                            .dynamicTypeSize(effectiveTypeSize)
                    } else {
                        ReceiptLockScreen()
                    }
                }
                .sheet(isPresented: $rereading) {
                    if let image = workspace.image, !rereadFields.isEmpty {
                        ReceiptRereadView(workspace: workspace, image: image, boxes: boxes, fields: rereadFields, lineID: lineID, input: input) { event in
                            guard baselineIsCurrent, workspace.active, !workspace.privacyCovered else { return false }
                            do {
                                try input.useAssistedReading(event)
                                previewID = nil
                                if event.field == .date, let date = ReceiptDateSelection.date(input.date) { purchaseDate = date }
                                return true
                            } catch { return false }
                        }
                    }
                }
                .sheet(isPresented: $expanded) {
                    NavigationStack {
                        if workspace.active && !workspace.privacyCovered, let image = workspace.image {
                            VStack {
                                ZoomReceiptImage(bytes: image.bytes, boxes: boxes, reduceMotion: reduceMotion, zoomTarget: expandedZoomTarget, rasterID: "expandedSourceRaster")
                                ReceiptSourceZoomControls(target: expandedZoomTarget, prefix: "expanded").padding()
                            }.navigationTitle("Original image").navigationBarTitleDisplayMode(.inline)
                                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { expanded = false }.accessibilityIdentifier("closeExpandedOriginal") } }
                        }
                    }
                }
        }.interactiveDismissDisabled(workspace.saving).tint(.primary).accessibilityIdentifier("focusedCorrectionScreen")
            #if DEBUG
            .dynamicTypeSize(effectiveTypeSize)
            #endif
    }
    private func merchantText(_ heading: ReceiptOCRLine) -> String {
        heading.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var merchantHeadingChoices: some View {
        Section {
            ForEach(merchantHeadings) { heading in
                let text = merchantText(heading)
                Button {
                    editing = nil
                    input.merchant = text
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(text)
                            if heading.id == suggestedHeadingID {
                                Text("Suggested by Apple Intelligence").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: input.merchant == text ? "checkmark.circle.fill" : "circle")
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(input.merchant == text ? .isSelected : [])
                .accessibilityIdentifier("merchantHeaderCandidate")
            }
        } header: {
            Text("From the receipt header")
        } footer: {
            Text("Choose the printed name, or enter it above.")
        }
    }

    @ViewBuilder private func savedLineOverview(_ detailLine: ReceiptWorkspace.DetailLine, receipt: ReceiptRecord) -> some View {
        let fields = receipt.current.fields
        let item = fields.items.first { $0.id == detailLine.id }
        let adjustment = fields.adjustments.first { $0.id == detailLine.id }
        let name = item?.paperName ?? adjustment?.label ?? baseline.lines.first { $0.id == detailLine.id }?.name.nilIfEmpty ?? "Unnamed line"
        Section {
            VStack(alignment: .leading, spacing: 14) {
                PurchaseItemHeading(name: name, code: item?.sku)
                if let amount = item?.amount ?? adjustment?.amount {
                    Text(PurchasePresentation.price(amount))
                        .font(.title.weight(.semibold).monospacedDigit())
                        .accessibilityIdentifier("savedLinePrice")
                } else {
                    Text("Price unavailable").font(.subheadline).foregroundStyle(.secondary)
                }
                if fields.merchant != nil || fields.purchaseDate != nil {
                    SlipPerforation()
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            if let merchant = fields.merchant { Text(merchant).fixedSize() }
                            Spacer(minLength: 0)
                            if fields.purchaseDate != nil { Text(PurchasePresentation.date(fields.purchaseDate)).fixedSize() }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            if let merchant = fields.merchant { Text(merchant) }
                            if fields.purchaseDate != nil { Text(PurchasePresentation.date(fields.purchaseDate)) }
                        }
                    }.font(.subheadline).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 8)
        }
        if let item, item.quantity != nil || item.unitPrice != nil {
            Section {
                if let quantity = item.quantity {
                    LabeledContent("Quantity", value: ExactInput.quantity(quantity) + (item.unit.map { " " + $0 } ?? ""))
                }
                if let price = item.unitPrice {
                    LabeledContent("Unit price", value: PurchasePresentation.price(price) + "/" + item.paperPriceUnit)
                }
            }
        }
        Section {
            if let item {
                let purchase = PurchaseEndpoint(receiptID: receipt.id, lineID: item.id)
                NavigationLink {
                    PurchaseHistoryView(workspace: workspace, endpoint: purchase)
                } label: { Label("Purchase history", systemImage: "clock.arrow.circlepath") }
                    .accessibilityIdentifier("openPurchaseHistory")
                NavigationLink {
                    ReceiptItemCareView(workspace: workspace, receipt: receipt, item: item)
                } label: { Label("Returns & warranty", systemImage: "shield.checkered") }
                    .accessibilityIdentifier("itemCare")
                Button("Add to Shopping List", systemImage: "checklist") { shoppingPurchase = purchase }
                    .accessibilityIdentifier("addPurchaseToShoppingList")
            }
            Button("View original", systemImage: "doc.viewfinder") { expanded = true }
                .disabled(workspace.image == nil).accessibilityIdentifier("viewSavedLineOriginal")
            Button("Edit line", systemImage: "pencil") { editingSavedLine = true }
                .accessibilityIdentifier("editSavedLine")
        }
    }

    private var preview: ReceiptReviewOption? {
        reviewOptions.first { $0.id == previewID }
    }

    @ViewBuilder private var evidenceChoices: some View {
        if !reviewOptions.isEmpty {
            Text("Choose a reading to inspect it on the original. Your edits stay unchanged until you use it.")
                .font(.footnote).foregroundStyle(.secondary)
            ForEach(reviewOptions) { option in
                Button {
                    editing = nil
                    previewID = previewID == option.id ? nil : option.id
                } label: {
                    HStack {
                        Text(option.field == .date ? "Date" : option.field == .total ? "Total" : "Subtotal")
                        Spacer()
                        Text(option.text).monospacedDigit()
                        Image(systemName: previewID == option.id ? "checkmark.circle.fill" : "viewfinder")
                    }.frame(minHeight: 44)
                }.buttonStyle(.borderless)
                    .accessibilityIdentifier("previewEvidence\(option.id)")
            }
            if let preview {
                Button("Use \(preview.text) in this draft") {
                    guard baselineIsCurrent, workspace.active, !workspace.privacyCovered else { return }
                    switch preview.field {
                    case .date:
                        input.date = preview.text
                        if let date = ReceiptDateSelection.date(input.date) { purchaseDate = date }
                    case .total: input.total = preview.text
                    case .subtotal:
                        input.subtotalNotPrinted = false
                        input.subtotal = preview.text
                    case .merchant: break
                    }
                }.disabled(preview.amount != nil && ExactInput.currency(input.currency)?.minorUnitScale != 2)
                    .accessibilityIdentifier("usePreviewEvidence")
            }
        }
    }

    private var originalComparison: some View {
        Section {
            if workspace.active && !workspace.privacyCovered, let image = workspace.image {
                ZoomReceiptImage(bytes: image.bytes, boxes: boxes, reduceMotion: reduceMotion, zoomTarget: zoomTarget, rasterID: "focusedSourceRaster", onRaster: { sourceRaster = $0 })
                    .frame(height: effectiveTypeSize.isAccessibilitySize ? 180 : 150).accessibilityIdentifier("focusedSourceImage")
                let sourceToolsLayout = effectiveTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout())
                sourceToolsLayout {
                    ReceiptSourceZoomControls(target: zoomTarget, prefix: "focused")
                    if !effectiveTypeSize.isAccessibilitySize { Spacer() }
                    Button("Expand original", systemImage: "arrow.up.left.and.arrow.down.right") { editing = nil; expanded = true }
                        .labelStyle(.iconOnly).buttonStyle(ReceiptSecondaryStyle())
                        .accessibilityIdentifier("expandFocusedOriginal")
                }
                evidenceChoices
                Button("Reread an area", systemImage: "text.viewfinder") { editing = nil; rereading = true }
                    .buttonStyle(ReceiptSecondaryStyle()).disabled(rereadFields.isEmpty).accessibilityIdentifier("focusedReread")
                if rereadFields.isEmpty {
                    Text("Choose an existing line or add a purchase above, then reread its amount or description.")
                        .font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("focusedChooseLineHint")
                }
                if sources.count > 1, case .source = check.target {
                    HStack {
                        Button("Previous row") { sourceIndex -= 1 }.disabled(sourceIndex == 0)
                        Spacer()
                        Text("\(sourceIndex + 1) of \(sources.count)").monospacedDigit()
                        Spacer()
                        Button("Next row") { sourceIndex += 1 }.disabled(sourceIndex == sources.count - 1)
                    }.frame(minHeight: 44).buttonStyle(.borderless)
                }
            } else { Text("Original unavailable. Close this check and reopen the receipt.") }
        } header: { Text("Original comparison") }
        footer: {
            Text(boxes.isEmpty ? "No position is available for this check. Compare the full original." : "Compare the photo; read text may contain errors.").font(.footnote)
        }
    }

    private var rereadFields: [ReceiptAssistedField] {
        check.rereadFields(lineID: lineID)
    }

    private func apply() {
        editing = nil
        guard baselineIsCurrent else { error = "The receipt changed. Cancel and reopen this check."; return }
        guard ReceiptFocusedCorrection.canApply(input, replacing: baseline) else { error = "Check typed dates, amounts and quantities. Missing values may stay blank."; return }
        if let detailLine {
            if input == baseline { dismiss(); return }
            guard input.canSaveDraft else { error = "Check the typed quantities, prices and amounts before saving."; return }
            workspace.saveDetailLine(input, revision: detailLine.revision)
            return
        }
        workspace.applyFocusedCorrection(input, check: check, markChecked: !isSourceGroup || groupChecked)
        dismiss()
    }
}
