import SwiftUI

struct ReceiptReviewView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var workspace: ReceiptWorkspace
    var editing: FocusState<String?>.Binding
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectingDate = false
    @State private var pendingDate = Date()
    @State private var focusedCheck: ReceiptReviewGuidance?
    @State private var showSuggestions = false
    @State private var showOtherFixes = false
    @State private var allChecks = false
    @State private var showChecked = false
    private var reconciliationResult: ReceiptReconciliation { workspace.draft.reconciliation }
    private var checks: [ReceiptReviewGuidance] { ReceiptReviewGuidance.checks(draft: workspace.draft, extraction: workspace.extraction) }

    private func field(_ key: WritableKeyPath<ReceiptReviewDraft, String>) -> Binding<String> {
        Binding(get: { workspace.draft[keyPath: key] }, set: { value in workspace.updateDraft { $0[keyPath: key] = value } })
    }
    @State private var openedEditor = false
    @State private var hasShownPaper = false
    @State private var pendingTarget: ReceiptReviewSection?

    private var canStartWithPaper: Bool {
        guard workspace.selected == nil else { return false }
        let draft = workspace.draft
        return hasShownPaper || !draft.lines.isEmpty || !draft.merchant.isEmpty
            || !draft.date.isEmpty || !draft.subtotal.isEmpty || !draft.total.isEmpty
    }

    var body: some View {
        Group {
            if canStartWithPaper && !openedEditor {
                paperReview.onAppear { hasShownPaper = true }
            } else {
                editor.onAppear {
                    openedEditor = true
                    if let target = workspace.takeResumedEditTarget() { pendingTarget = target }
                }
            }
        }
        .sheet(item: $focusedCheck) { ReceiptFocusedCorrectionView(workspace: workspace, check: $0) }
    }

    private var paperReview: some View {
        let draft = workspace.draft
        let reconciliation = draft.reconciliation
        let guidance = ReceiptReviewGuidance.checks(draft: draft, extraction: workspace.extraction,
                                                    reconciliation: reconciliation)
        let pending = guidance.filter { !$0.isChecked(in: draft) }
        let checked = guidance.filter { $0.isChecked(in: draft) }
        let fields = draft.fields
        var attention = Set(pending.compactMap(paperTarget))
        attention.formUnion(reconciliation.fixes.map(\.target))
        let suggestions = pending.filter { !$0.requiresCorrection }
        if fields.currency == nil { attention.insert(.currency) }
        if fields.items.isEmpty { attention.insert(.items) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let first = reconciliation.fixes.first {
                    VStack(alignment: .leading, spacing: 0) {
                        paperFix(first, pending: pending, primary: true)
                        let remaining = reconciliation.fixes.dropFirst()
                        if !remaining.isEmpty {
                            Divider()
                            Button {
                                withAnimation(ReceiptAccessibility.reduceMotion(reduceMotion) ? nil : .smooth(duration: 0.22)) {
                                    showOtherFixes.toggle()
                                }
                            } label: {
                                HStack {
                                    Text("\(remaining.count) more to fix")
                                    Spacer()
                                    Image(systemName: showOtherFixes ? "chevron.up" : "chevron.down")
                                        .font(.caption.weight(.semibold)).accessibilityHidden(true)
                                }
                                .font(.subheadline.weight(.medium))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("otherRequiredFixes")
                            .accessibilityValue(showOtherFixes ? "Expanded" : "Collapsed")
                            if showOtherFixes {
                                ForEach(remaining, id: \.target) { fix in
                                    Divider()
                                    paperFix(fix, pending: pending, primary: false)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .modifier(SlipPanel(radius: 18))
                } else if let suggestion = suggestions.first {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Optional check", systemImage: "magnifyingglass").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        checkButton(suggestion)
                    }
                    .padding(12)
                    .modifier(SlipPanel(radius: 18))
                }
                paperTools(pending: reconciliation.fixes.isEmpty ? Array(suggestions.dropFirst()) : suggestions,
                           checked: checked)
                ReceiptPaper(
                    fields: fields, input: draft, taxedMarkers: workspace.extraction?.paperTaxedMarkers ?? [],
                    editLine: { id in
                        focusedCheck = paperCorrection(for: .line(id), pending: pending)
                    },
                    reviewAttention: attention,
                    reviewField: { target in
                        if let correction = paperCorrection(for: target, pending: pending) {
                            focusedCheck = correction
                        } else {
                            openEditor(at: target)
                        }
                    }
                )
                reviewFeedback
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .scrollClipDisabled().scrollEdgeEffectStyle(.soft, for: .vertical)
        .accessibilityIdentifier("paperReview")
    }

    private func paperFix(_ fix: ReceiptReconciliation.Fix, pending: [ReceiptReviewGuidance], primary: Bool) -> some View {
        blocker(target: fix.target, message: fix.messages.joined(separator: " "),
                correction: paperCorrection(for: fix.target, pending: pending), primary: primary) {
            openEditor(at: $0)
        }
        .padding(.vertical, 4)
    }

    private func paperTools(pending: [ReceiptReviewGuidance], checked: [ReceiptReviewGuidance]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                if !pending.isEmpty || !checked.isEmpty {
                    suggestionsToggle(pending.count)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Button("Edit fields", systemImage: "pencil") { openEditor() }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("editReviewFields")
            }
            if showSuggestions {
                checkList(pending: pending, checked: checked)
            }
        }
    }

    private func openEditor(at target: ReceiptReviewSection? = nil) {
        editing.wrappedValue = nil
        pendingTarget = target
        openedEditor = true
    }

    private func paperTarget(_ check: ReceiptReviewGuidance) -> ReceiptReviewSection? {
        switch check.target {
        case .receipt: return .receipt
        case .currency: return .currency
        case .date: return .date
        case .subtotal: return .subtotal
        case .total: return .total
        case .line(let id): return .line(id)
        case .source: return nil
        }
    }

    private func paperCorrection(for target: ReceiptReviewSection, pending: [ReceiptReviewGuidance]) -> ReceiptReviewGuidance? {
        if let check = pending.first(where: { paperTarget($0) == target }) { return check }
        if target == .currency, let details = pending.first(where: { $0.id == "receipt" }) { return details }
        if let line = requiredLine(for: target) { return .forLine(line) }
        if target == .subtotal || target == .total {
            let title = target == .subtotal ? String(localized: "Check the subtotal") : String(localized: "Check the total")
            return ReceiptReviewGuidance(id: "summary", title: title,
                message: "Compare the printed amounts with the original receipt.",
                target: target == .subtotal ? .subtotal : .total, sourceLineIDs: [], requiresCorrection: true)
        }
        return nil
    }

    private var editor: some View {
        ScrollViewReader { proxy in
            Form {
                if hasShownPaper {
                    Section {
                        Button("Back to receipt", systemImage: "doc.text") {
                            editing.wrappedValue = nil
                            openedEditor = false
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("returnToReviewPaper")
                    }
                }
                if let target = reconciliationResult.firstTarget, let message = reconciliationResult.issues.first {
                    Section {
                        blocker(target: target, message: message, correction: editorCorrection(for: target)) { target in
                            editing.wrappedValue = nil
                            proxy.scrollTo(target, anchor: .top)
                        }
                    }
                }
                if !checks.isEmpty {
                    Section { suggestedChecks }
                }
                Section {
                    LabeledContent("Merchant") { TextField("Required", text: field(\.merchant), axis: typeSize > .large ? .vertical : .horizontal).multilineTextAlignment(.trailing).focused(editing, equals: "merchant").accessibilityIdentifier("merchantField") }
                    .id(ReceiptReviewSection.receipt)
                    Button {
                        editing.wrappedValue = nil
                        pendingDate = ReceiptDateSelection.date(workspace.draft.date) ?? Date()
                        selectingDate = true
                    } label: {
                        LabeledContent("Date") {
                            if let date = ReceiptDateSelection.date(workspace.draft.date) {
                                Text(date.formatted(date: .abbreviated, time: .omitted))
                            } else { Label("Choose date", systemImage: "calendar") }
                        }
                    }.foregroundStyle(.primary).accessibilityIdentifier("dateField").id(ReceiptReviewSection.date)
                    Picker("Currency", selection: field(\.currency)) {
                        Text("Choose currency").tag("")
                        ForEach(ExactInput.currencies.keys.sorted(), id: \.self) { Text($0).tag($0) }
                    }.accessibilityIdentifier("currencyField").id(ReceiptReviewSection.currency)
                    if let context = workspace.draft.currencyContextMessage {
                        Text(context).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("currencyContext")
                    }
                } header: { Text("Receipt").foregroundStyle(Color(uiColor: .label)) }
                Section {
                    ForEach(workspace.draft.lines.filter { $0.kind == "purchase" }) { line in
                        ReceiptLineEditor(workspace: workspace, id: line.id, editing: editing)
                            .id(ReceiptReviewSection.line(line.id))
                    }
                    Button("Add purchase", systemImage: "plus") { workspace.updateDraft { $0.lines.append(.blank()) } }
                        .frame(minHeight: 44).accessibilityIdentifier("addPurchase")
                    .id(ReceiptReviewSection.items)
                } header: { Text("Items").foregroundStyle(Color(uiColor: .label)) }
                Section {
                    LabeledContent("Printed subtotal") {
                        TextField("Missing", text: field(\.subtotal)).keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing).focused(editing, equals: "subtotal").accessibilityIdentifier("subtotalField")
                    }
                    .id(ReceiptReviewSection.subtotal)
                    if workspace.draft.subtotal.isEmpty {
                        Toggle("Subtotal is not printed", isOn: Binding(get: { workspace.draft.subtotalNotPrinted }, set: { value in workspace.updateDraft { $0.subtotalNotPrinted = value } }))
                            .tint(.green).accessibilityIdentifier("subtotalNotPrinted")
                    }
                } header: { Text("Subtotal").foregroundStyle(Color(uiColor: .label)) }
                Section {
                    ForEach(workspace.draft.lines.filter { $0.kind != "purchase" }) { line in
                        ReceiptLineEditor(workspace: workspace, id: line.id, editing: editing)
                            .id(ReceiptReviewSection.line(line.id))
                    }
                    Menu {
                        ForEach(["discount", "tax", "deposit", "tip", "other"], id: \.self) { kind in
                            Button(kind.capitalized) { workspace.updateDraft { $0.lines.append(.blank(kind: kind)) } }
                        }
                    } label: { Label("Add adjustment", systemImage: "plus").frame(minHeight: 44) }.accessibilityIdentifier("addAdjustment")
                } header: { Text("Adjustments").foregroundStyle(Color(uiColor: .label)) }
                footer: { Text("Discounts are negative. Enter printed taxes and fees only.").foregroundStyle(Color(uiColor: .label)) }
                Section {
                    LabeledContent("Printed total") {
                        TextField("Required to finish", text: field(\.total)).keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing).focused(editing, equals: "total").accessibilityIdentifier("totalField")
                    }
                    .id(ReceiptReviewSection.total)
                    reconciliation
                } header: { Text("Total").foregroundStyle(Color(uiColor: .label)) }
                Section {
                    reviewFeedback
                    Text("Saved on this device. Export an encrypted backup in Settings to keep a restorable copy.")
                        .font(.footnote).foregroundStyle(.primary).accessibilityIdentifier("reviewStorageFooter")
                }

            }
            .task(id: pendingTarget) {
                guard let target = pendingTarget else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                proxy.scrollTo(target, anchor: .top)
                pendingTarget = nil
            }
            .listSectionSpacing(20).scrollDismissesKeyboard(.interactively)
            .scrollClipDisabled().scrollEdgeEffectStyle(.soft, for: .vertical)
            .contentMargins(.bottom, 28, for: .scrollContent)
            .accessibilityIdentifier("reviewScreen")
            .sheet(isPresented: $selectingDate) {
                NavigationStack {
                    ScrollView {
                        DatePicker("Purchase date", selection: $pendingDate, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .environment(\.calendar, ReceiptDateSelection.calendar())
                            .accessibilityIdentifier("receiptDatePicker")
                        if !workspace.draft.date.isEmpty {
                            Button("Clear date", role: .destructive) {
                                workspace.updateDraft { $0.date = "" }; selectingDate = false
                            }.accessibilityIdentifier("clearReceiptDate")
                        }
                    }.padding().navigationTitle("Purchase date").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { selectingDate = false }.accessibilityIdentifier("cancelReceiptDate")
                            }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") {
                                    let date = ReceiptDateSelection.text(pendingDate)
                                    workspace.updateDraft { $0.date = date }; selectingDate = false
                                }.accessibilityIdentifier("confirmReceiptDate")
                            }
                        }
                }.presentationDetents([.medium, .large])
            }
        }
    }

    @ViewBuilder private var reviewFeedback: some View {
        if let error = workspace.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle").accessibilityIdentifier("saveError")
        }
        if workspace.saving { ProgressView("Saving locally") }
        if !workspace.draft.canSaveDraft {
            Text("Choose a valid purchase date and check typed quantities or amounts before saving a draft. Missing fields can remain blank.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var suggestedChecks: some View {
        let pending = checks.filter { !$0.isChecked(in: workspace.draft) }
        let checked = checks.filter { $0.isChecked(in: workspace.draft) }
        if !pending.isEmpty || !checked.isEmpty {
            suggestionsToggle(pending.count)
            if showSuggestions { checkList(pending: pending, checked: checked) }
        }
    }

    private func suggestionsToggle(_ count: Int) -> some View {
        Button { showSuggestions.toggle() } label: {
            HStack(spacing: 6) {
                Text("Optional checks")
                Text("\(count)").monospacedDigit()
                Image(systemName: showSuggestions ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .frame(minHeight: 44).contentShape(Rectangle())
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("reviewSuggestions")
        .accessibilityValue(showSuggestions ? "Expanded" : "Collapsed")
    }

    @ViewBuilder private func checkList(pending: [ReceiptReviewGuidance], checked: [ReceiptReviewGuidance]) -> some View {
        ForEach(pending.prefix(allChecks ? pending.count : 3)) { check in
            checkButton(check)
        }
        if pending.count > 3 {
            Button(allChecks ? "Show fewer checks" : "Show all \(pending.count) checks") { allChecks.toggle() }
                .frame(minHeight: 44).accessibilityIdentifier("showAllChecks")
        }
        if !checked.isEmpty {
            DisclosureGroup("\(checked.count) checked", isExpanded: $showChecked) {
                ForEach(checked) { check in checkButton(check) }
            }.accessibilityIdentifier("checkedGuidance")
        }
    }

    private func requiredLine(for target: ReceiptReviewSection) -> EditableReceiptLine? {
        guard case .line(let id) = target else { return nil }
        return workspace.draft.lines.first { $0.id == id }
    }

    private func editorCorrection(for target: ReceiptReviewSection) -> ReceiptReviewGuidance? {
        if let line = requiredLine(for: target) { return .forLine(line) }
        guard target == .receipt, workspace.selected == nil,
              workspace.draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return checks.first { $0.target == .receipt && $0.requiresCorrection }
    }

    private func blocker(target: ReceiptReviewSection, message: String, correction: ReceiptReviewGuidance?, primary: Bool = true,
                         open: @escaping (ReceiptReviewSection) -> Void) -> some View {
        Button {
            editing.wrappedValue = nil
            if let correction {
                focusedCheck = correction
            } else {
                open(target)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    if primary { Text("Required to finish").font(.subheadline.weight(.semibold)) }
                    if let name = requiredLine(for: target)?.name.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty {
                        Text(name).font(.footnote.weight(.medium))
                    }
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(primary ? "reviewBlocker" : "reviewAdditionalFix")
        .accessibilityHint(correction == nil ? "Opens the field that needs attention" : "Opens editing with the original receipt")
    }

    private func checkButton(_ check: ReceiptReviewGuidance) -> some View {
        Button {
            editing.wrappedValue = nil
            focusedCheck = check
        } label: {
            HStack(spacing: 12) {
                Image(systemName: check.isChecked(in: workspace.draft) ? "checkmark.circle" : "doc.text.magnifyingglass")
                VStack(alignment: .leading, spacing: 4) {
                    Text(check.title).font(.body.weight(.medium))
                    Text(check.message).font(.footnote)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption)
            }.foregroundStyle(.primary).frame(minHeight: 44)
        }.buttonStyle(.borderless).accessibilityIdentifier("reviewCheck-" + check.id)
            .accessibilityHint("Opens focused editing and original photo comparison")
    }
    private var reconciliation: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let difference = workspace.draft.reconciliation.difference {
                Label(difference == 0 ? "Line amounts match the total" : "Difference: \(ExactInput.format(difference, scale: ExactInput.currency(workspace.draft.currency)?.minorUnitScale ?? 2)) \(workspace.draft.currency)", systemImage: difference == 0 ? "equal.circle" : "exclamationmark.circle")
                    .font(.headline).accessibilityIdentifier("reconciliation")
            } else { Label("Cannot reconcile yet", systemImage: "questionmark.circle").font(.headline).accessibilityIdentifier("reconciliation") }
            if let note = workspace.draft.reconciliation.subtotalNote { Text(note).font(.footnote).foregroundStyle(.primary) }
            ForEach(workspace.draft.reconciliation.issues, id: \.self) { Text($0).font(.subheadline) }
        }.padding(.vertical, 8).accessibilityElement(children: .combine)
    }
}

/// The picker handles local calendar days; persisted receipt dates remain civil Gregorian dates.
enum ReceiptDateSelection {
    static func calendar(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        return calendar
    }
    static func date(_ text: String, timeZone: TimeZone = .current) -> Date? {
        guard let value = ExactInput.date(text) else { return nil }
        return calendar(timeZone: timeZone).date(from: DateComponents(year: value.year, month: value.month, day: value.day, hour: 12))
    }
    static func text(_ date: Date, timeZone: TimeZone = .current) -> String {
        let components = calendar(timeZone: timeZone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!)
    }
}

private struct ReceiptLineEditor: View {
    var workspace: ReceiptWorkspace
    let id: UUID
    var editing: FocusState<String?>.Binding
    @Environment(\.dynamicTypeSize) private var typeSize
    private var line: EditableReceiptLine? { workspace.draft.lines.first { $0.id == id } }
    private func field(_ key: WritableKeyPath<EditableReceiptLine, String>) -> Binding<String> {
        Binding(get: { line?[keyPath: key] ?? "" }, set: { value in
            workspace.updateDraft { draft in
                if let i = draft.lines.firstIndex(where: { $0.id == id }) { draft.lines[i][keyPath: key] = value }
            }
        })
    }
    var body: some View {
        if let line {
            VStack(alignment: .leading, spacing: 12) {
                TextField(line.kind == "purchase" ? "Printed item description" : "Printed adjustment label", text: field(\.name), axis: .vertical)
                    .font(.body.weight(.medium)).focused(editing, equals: "name-\(id)").accessibilityLabel("Line description")
                    .accessibilityIdentifier("lineName-\(id)")
                Picker("Type", selection: field(\.kind)) {
                    ForEach(["purchase", "discount", "tax", "deposit", "tip", "other"], id: \.self) { Text($0.capitalized).tag($0) }
                }
                if line.kind == "discount" {
                    ReceiptDiscountScopePicker(lines: workspace.draft.lines, selection: Binding(
                        get: { self.line?.discountScope },
                        set: { scope in
                            workspace.updateDraft { draft in
                                if let index = draft.lines.firstIndex(where: { $0.id == id }) {
                                    draft.lines[index].discountScope = scope
                                }
                            }
                        }
                    ))
                }
                if line.kind == "purchase" {
                    LabeledContent("Quantity") {
                        TextField("1 (default)", text: field(\.quantity)).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused(editing, equals: "quantity-\(id)")
                            .accessibilityLabel("Printed quantity").accessibilityIdentifier("lineQuantity-\(id)")
                    }
                }
                if line.kind == "purchase", line.unit != nil {
                    LabeledContent("Unit") {
                        TextField("Unknown", text: Binding(get: { self.line?.unit ?? "" }, set: { value in
                            workspace.updateDraft { draft in
                                if let index = draft.lines.firstIndex(where: { $0.id == id }) {
                                    draft.lines[index].unit = value
                                }
                            }
                        })).multilineTextAlignment(.trailing).focused(editing, equals: "unit-\(id)")
                            .accessibilityIdentifier("lineUnit-\(id)")
                    }
                }
                if line.kind == "purchase", line.unitPrice != nil || line.unitPriceText != nil {
                    LabeledContent("Unit price") {
                        TextField("Unknown", text: Binding(get: { self.line?.editableUnitPrice ?? "" }, set: { value in
                            workspace.updateDraft { draft in
                                if let index = draft.lines.firstIndex(where: { $0.id == id }) { draft.lines[index].unitPriceText = value }
                            }
                        })).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                            .focused(editing, equals: "unitPrice-\(id)").accessibilityIdentifier("lineUnitPrice-\(id)")
                    }
                }
                LabeledContent("Line amount") {
                    TextField("Missing", text: field(\.amount)).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).focused(editing, equals: "amount-\(id)")
                        .accessibilityLabel("Printed line amount").accessibilityIdentifier("lineAmount-\(id)")
                }
                HStack {
                    Button("Source", systemImage: "doc.viewfinder") { editing.wrappedValue = nil; workspace.showSource(ids: line.sourceLineIDs) }
                        .frame(minHeight: 44).disabled(line.sourceLineIDs.isEmpty).accessibilityHint("Highlights the OCR observations linked to this line")
                    Spacer()
                    Button("Remove", systemImage: "minus.circle", role: .destructive) { workspace.updateDraft { $0.lines.removeAll { $0.id == id } } }
                        .frame(minHeight: 44).foregroundStyle(.primary).accessibilityLabel("Remove this line")
                }.buttonStyle(.borderless)
                if line.sourceLineIDs.isEmpty { Text("Manually entered · compare with original").font(.caption).foregroundStyle(.primary) }
            }.padding(.vertical, 10).accessibilityElement(children: .contain)
        }
    }
}

struct ReceiptDiscountScopePicker: View {
    let lines: [EditableReceiptLine]
    @Binding var selection: ReceiptDiscountScope?

    var body: some View {
        let purchases = lines.filter { $0.kind == "purchase" }
        Picker("Applies to", selection: $selection) {
            Text("Unconfirmed").tag(nil as ReceiptDiscountScope?)
            Text("Subtotal").tag(Optional(ReceiptDiscountScope.subtotal))
            ForEach(Array(purchases.enumerated()), id: \.element.id) { index, item in
                Text("\(index + 1). \(item.name.nilIfEmpty ?? "Unnamed item")")
                    .tag(Optional(ReceiptDiscountScope.item(item.id)))
            }
        }
        .accessibilityIdentifier("discountScope")
    }
}

struct ReceiptPaper: View {
    let fields: ReceiptFields
    var input: ReceiptReviewDraft? = nil
    var showsSurface = true
    var reviewed = false
    var taxedMarkers: Set<String> = []
    var highlightedLineID: UUID? = nil
    var editLine: ((UUID) -> Void)?
    var reviewAttention: Set<ReceiptReviewSection> = []
    var reviewField: ((ReceiptReviewSection) -> Void)?
    var openMatchedPurchaseHistory: (() -> Void)?
    var addMatchedPurchase: (() -> Void)?
    var matchedItemVisibility: ((Bool) -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize
    private let rowSpacing: CGFloat = 14
    private let detailSpacing: CGFloat = 5
    private let detailIndent: CGFloat = 12
    private var minimumRowHeight: CGFloat? { typeSize.isAccessibilitySize ? 44 : nil }

    private func money(_ value: ReceiptMoney?, raw: String? = nil) -> String {
        value.map { ExactInput.format($0.minorUnits, scale: $0.currency.minorUnitScale) } ?? raw?.nilIfEmpty ?? "Missing"
    }
    var body: some View {
        content.background { if showsSurface { ReceiptPaperBackground() } }.receiptPaperStyle()
    }
    private var content: some View {
        let discounts = fields.adjustments.filter { $0.kind == .discount }
        let references = discounts.contains { $0.discountScope == nil }
            ? ReceiptDiscountReferences(merchant: fields.merchant, items: fields.items) : nil
        let itemIDs = Set(fields.items.map(\.id))
        var linked: [UUID: [ReceiptAdjustment]] = [:]
        var basket: [ReceiptAdjustment] = []
        var unassigned: [ReceiptAdjustment] = []
        for discount in discounts {
            switch discount.discountScope {
            case .subtotal:
                basket.append(discount)
            case .item(let id) where itemIDs.contains(id):
                linked[id, default: []].append(discount)
            case nil:
                if let id = references?.itemID(for: discount.label) {
                    linked[id, default: []].append(discount)
                } else {
                    unassigned.append(discount)
                }
            case .item:
                unassigned.append(discount)
            }
        }
        return VStack(alignment: .leading, spacing: rowSpacing) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    reviewRow(.receipt, identifier: "reviewPaperMerchant") {
                        Text(fields.merchant ?? String(localized: "Merchant missing"))
                            .font(.title2.bold())
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("receiptPaperMerchant")
                    }
                    Spacer(minLength: 0)
                    if reviewed { ReceiptReviewedMark() }
                }
                paperMetadata
            }
            SlipPerforation()
            VStack(alignment: .leading, spacing: rowSpacing) {
                ForEach(fields.items) { item in
                    if item.id == highlightedLineID, let openMatchedPurchaseHistory {
                        VStack(alignment: .leading, spacing: 2) {
                            itemGroup(item, discounts: linked[item.id, default: []])
                            let layout = typeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                : AnyLayout(HStackLayout(spacing: 16))
                            layout {
                                Button(action: openMatchedPurchaseHistory) {
                                    Label("History", systemImage: "clock.arrow.circlepath")
                                        .frame(minHeight: 44).contentShape(Rectangle())
                                }
                                    .accessibilityLabel("Purchase history")
                                    .accessibilityIdentifier("searchPurchaseHistory")
                                if let addMatchedPurchase {
                                    Button(action: addMatchedPurchase) {
                                        Label("Add to list", systemImage: "plus.circle")
                                            .frame(minHeight: 44).contentShape(Rectangle())
                                    }
                                        .accessibilityLabel("Add to Shopping List")
                                        .accessibilityIdentifier("searchBuyAgain")
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.footnote.weight(.semibold))
                            .fontDesign(.default)
                            .foregroundStyle(.primary)
                        }
                        .onGeometryChange(for: Bool?.self) { geometry in
                            guard let viewport = geometry.bounds(of: .scrollView), viewport.height > 0 else { return nil }
                            return viewport.minY <= 0 && viewport.maxY >= geometry.size.height
                        } action: { visible in
                            if let visible { matchedItemVisibility?(visible) }
                        }
                        .id(item.id)
                    } else {
                        itemGroup(item, discounts: linked[item.id, default: []])
                            .id(item.id)
                    }
                }
            }
            if fields.items.isEmpty {
                reviewRow(.items, identifier: "reviewPaperPurchases") {
                    Text(reviewField == nil ? "Purchases missing" : "Add purchases")
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: rowSpacing) {
                reviewRow(.subtotal, identifier: "reviewPaperSubtotal") {
                    amountRow(String(localized: "Subtotal"), fields.subtotal, raw: input?.subtotalNotPrinted == true ? String(localized: "Not printed") : input?.subtotal)
                        .fontWeight(.semibold)
                        .frame(minHeight: minimumRowHeight)
                }
                adjustmentRows(basket)
                adjustmentRows(unassigned, title: "Unassigned discount")
                adjustmentRows(fields.adjustments.filter { $0.kind == .tax })
                adjustmentRows(fields.adjustments.filter { $0.kind != .discount && $0.kind != .tax })
            }
            .font(.subheadline)
            SlipPerforation()
            reviewRow(.total, identifier: "reviewPaperTotal") {
                amountRow(String(localized: "Total"), fields.total, raw: input?.total)
                    .font(.title2.bold()).accessibilityIdentifier("receiptPaperTotal")
            }
        }
        .fontDesign(.monospaced)
        .padding(.horizontal, typeSize.isAccessibilitySize ? 14 : 20)
        .padding(.top, 24)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private var paperMetadata: some View {
        let date = fields.purchaseDate == nil ? "Date missing" : PurchasePresentation.date(fields.purchaseDate)
        let currency = fields.currency?.code ?? "Currency missing"
        if reviewAttention.contains(.date) || reviewAttention.contains(.currency) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                reviewRow(.date, identifier: "reviewPaperDate") { Text(date).receiptPaperSecondaryInk() }
                reviewRow(.currency, identifier: "reviewPaperCurrency") { Text(currency).receiptPaperSecondaryInk() }
            }.font(.subheadline)
        } else {
            Text("\(date) · \(currency)").font(.subheadline).receiptPaperSecondaryInk()
        }
    }

    @ViewBuilder private func reviewRow<Content: View>(
        _ target: ReceiptReviewSection, identifier: String, @ViewBuilder content: () -> Content
    ) -> some View {
        if reviewAttention.contains(target), let reviewField {
            Button { reviewField(target) } label: {
                attentionRow { content() }
            }
            .buttonStyle(ReceiptRowPressStyle())
            .accessibilityIdentifier(identifier)
            .accessibilityValue("Needs review")
            .accessibilityHint("Opens the field for review")
        } else {
            content()
        }
    }

    private func attentionRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle")
                .font(.subheadline.weight(.semibold))
                .accessibilityHidden(true)
            content()
        }
        .frame(minHeight: 44, alignment: .leading)
        .padding(.horizontal, 6)
        .background(.orange.opacity(0.18), in: .rect(cornerRadius: 7))
        .contentShape(Rectangle())
    }

    private func itemGroup(_ item: ReceiptLine, discounts: [ReceiptAdjustment]) -> some View {
        let details = itemDetail(item)
        let isTaxed = item.taxMarker.map {
            taxedMarkers.contains($0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
        } ?? false
        return VStack(alignment: .leading, spacing: detailSpacing) {
            editableRow(item.id) {
                VStack(alignment: .leading, spacing: detailSpacing) {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
                    layout {
                        Text(item.paperName)
                            .fontWeight(.medium)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minWidth: 48, maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 6) {
                            if typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                            if isTaxed { taxBadge.fixedSize() }
                            itemPrice(item.amount, lineID: item.id).fontWeight(.medium)
                        }
                        .layoutPriority(1)
                    }
                    if !details.isEmpty {
                        Text(details.replacingOccurrences(of: "Quantity ", with: "Qty ", options: .anchored))
                            .font(.footnote)
                            .accessibilityLabel(details)
                            .padding(.leading, detailIndent)
                            .receiptPaperSecondaryInk()
                    }
                }
                .accessibilityElement(children: .combine)
            }
            ForEach(discounts) { discount in
                editableRow(discount.id) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(adjustmentTitle(discount))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, detailIndent)
                        itemPrice(discount.amount, lineID: discount.id)
                    }
                    .font(.footnote)
                    .receiptPaperSecondaryInk()
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .font(.system(.subheadline, design: .monospaced))
    }

    private func itemDetail(_ item: ReceiptLine) -> String {
        var values: [String] = []
        if let quantity = item.quantity {
            let unit = item.unitPrice != nil && item.paperPriceUnit == "each" ? "" : item.unit.map { " " + $0 } ?? ""
            values.append("Quantity " + ExactInput.quantity(quantity) + unit)
        }
        if let price = item.unitPrice { values.append(money(price) + "/" + item.paperPriceUnit) }
        return values.joined(separator: " · ")
    }

    private var taxBadge: some View {
        Text("T")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
            .receiptPaperSecondaryInk()
            .accessibilityLabel("Taxed")
    }

    private func itemPrice(_ amount: ReceiptMoney?, lineID: UUID) -> some View {
        ReceiptPaperAmount(text: money(amount, raw: input?.lines.first { $0.id == lineID }?.amount))
    }

    private func adjustmentRows(_ adjustments: [ReceiptAdjustment], title: String? = nil) -> some View {
        ForEach(adjustments) { adjustment in
            editableRow(adjustment.id) {
                amountRow(title ?? adjustmentTitle(adjustment), adjustment.amount,
                          raw: input?.lines.first { $0.id == adjustment.id }?.amount, secondary: true)
            }
        }
    }
    private func adjustmentTitle(_ adjustment: ReceiptAdjustment) -> String {
        switch adjustment.kind {
        case .tax: return String(localized: "Tax")
        case .tip: return String(localized: "Tip")
        case .deposit: return String(localized: "Deposit")
        case .discount:
            let label = adjustment.label ?? ""
            let loyalty = label.range(of: #"\b(?:loyalty|members?|membership|rewards?|points)\b"#,
                                      options: [.regularExpression, .caseInsensitive]) != nil
            return loyalty ? String(localized: "Loyalty discount") : String(localized: "Discount")
        case .other: return adjustment.label ?? "Other charge"
        }
    }

    @ViewBuilder private func editableRow<Content: View>(_ id: UUID, @ViewBuilder content: () -> Content) -> some View {
        let needsReview = reviewAttention.contains(.line(id))
        let isHighlighted = highlightedLineID == id
        let row = content()
            .frame(maxWidth: .infinity, minHeight: minimumRowHeight, alignment: .leading)
            .background {
                if isHighlighted {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(.primary.opacity(0.10))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.primary.opacity(0.48)).frame(width: 3).padding(.vertical, 3)
                        }
                        .padding(.horizontal, -8)
                }
            }
        if let editLine {
            Button { editLine(id) } label: {
                if needsReview { attentionRow { row } }
                else { row.contentShape(Rectangle()) }
            }
            .buttonStyle(ReceiptRowPressStyle())
            .accessibilityValue(needsReview ? "Needs review" : isHighlighted ? "Search match" : "")
            .accessibilityHint("Edit this line")
            .accessibilityIdentifier("paperLine-" + id.uuidString)
        } else if isHighlighted {
            row
                .accessibilityHint("Purchase opened from history")
                .accessibilityIdentifier("historyHighlightedPurchase")
        } else {
            row
        }
    }
    private func amountRow(_ name: String, _ value: ReceiptMoney?, raw: String? = nil, secondary: Bool = false) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        return layout {
            Text(name)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            ReceiptPaperAmount(text: money(value, raw: raw))
        }
        .receiptPaperSecondaryInk(secondary)
        .accessibilityElement(children: .combine)
    }
}

/// Reserve a single trailing column before wrapping or truncating the description.
struct ReceiptPaperAmount: View {
    let text: String

    var body: some View {
        Text(text)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.45)
            .layoutPriority(1)
    }
}

struct ReceiptRowPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 7)
                    .fill(.primary.opacity(ReceiptAccessibility.contrast(contrast) == .increased ? 0.16 : 0.09))
                    .padding(.horizontal, -8)
                    .opacity(configuration.isPressed ? 1 : 0)
                    .animation(
                        configuration.isPressed || ReceiptAccessibility.reduceMotion(reduceMotion) ? nil : .easeOut(duration: 0.16),
                        value: configuration.isPressed
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

struct ReceiptReviewedMark: View {
    var body: some View {
        Image(systemName: "checkmark.circle.fill").font(.system(size: 18, weight: .medium))
            .foregroundStyle(.primary.opacity(0.65))
            .accessibilityLabel("Finished and saved").accessibilityIdentifier("receiptReviewedMark")
    }
}
