import SwiftUI

struct ReceiptWalletRuleDraft: Equatable {
    var merchants: Set<ReceiptHistoryChoice>
    var tags: Set<String>
    var dateMode = ReceiptBrowsingFilter.DateMode.any
    var month = ReceiptHistoryChoice.all
    var start = Date()
    var end = Date()

    init(_ rule: ReceiptWalletRule?) {
        merchants = rule?.merchants ?? []
        tags = rule?.tags ?? []
        switch rule?.purchaseDate {
        case .unknown:
            dateMode = .month
            month = .missing
        case .month(let key):
            dateMode = .month
            month = .value(key)
        case .day(let key):
            dateMode = .day
            start = ReceiptDateSelection.date(key) ?? start
        case .range(let first, let last):
            dateMode = .range
            start = ReceiptDateSelection.date(first) ?? start
            end = ReceiptDateSelection.date(last) ?? end
        case nil: break
        }
    }

    var rule: ReceiptWalletRule? {
        let date: ReceiptWalletRule.PurchaseDate?
        switch dateMode {
        case .any: date = nil
        case .month:
            switch month {
            case .all: date = nil
            case .missing: date = .unknown
            case .value(let key): date = .month(key)
            }
        case .day: date = .day(ReceiptBrowsingFilter.key(start))
        case .range:
            date = .range(start: ReceiptBrowsingFilter.key(start), end: ReceiptBrowsingFilter.key(end))
        }
        let configured = ReceiptWalletRule(merchants: merchants, tags: tags, purchaseDate: date)
        return configured.isEmpty ? nil : configured
    }

    var validation: String? {
        if dateMode == .range && ReceiptBrowsingFilter.key(start) > ReceiptBrowsingFilter.key(end) {
            return "The end date must follow the start date."
        }
        return rule?.isValid == false ? "Choose valid conditions for this wallet." : nil
    }

    var summary: String {
        guard let rule else { return "Off" }
        let count = (merchants.isEmpty ? 0 : 1) + (tags.isEmpty ? 0 : 1) + (rule.purchaseDate == nil ? 0 : 1)
        return count == 1 ? "1 condition" : "\(count) conditions"
    }
}

struct ReceiptWalletRuleForm: View {
    let workspace: ReceiptWorkspace
    @Binding var draft: ReceiptWalletRuleDraft

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    WalletRuleChoiceList(title: "Stores", choices: storeOptions, selected: $draft.merchants)
                } label: {
                    LabeledContent("Stores", value: summary(draft.merchants.count))
                }.accessibilityIdentifier("walletRuleStores")
                NavigationLink {
                    WalletRuleChoiceList(title: "Tags", choices: tagOptions, selected: $draft.tags)
                } label: {
                    LabeledContent("Tags", value: summary(draft.tags.count))
                }.accessibilityIdentifier("walletRuleTags")
            } footer: {
                Text("A receipt must meet each configured condition.")
            }
            Section("Purchase date") {
                Picker("Date", selection: $draft.dateMode) {
                    ForEach(ReceiptBrowsingFilter.DateMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
                }.accessibilityIdentifier("walletRuleDateMode")
                if draft.dateMode == .month {
                    Picker("Month", selection: $draft.month) {
                        Text("All months").tag(ReceiptHistoryChoice.all)
                        ForEach(monthOptions, id: \.self) { key in
                            Text(ReceiptHistory.monthTitle(key)).tag(ReceiptHistoryChoice.value(key))
                        }
                        Text("Date unavailable").tag(ReceiptHistoryChoice.missing)
                    }
                }
                if draft.dateMode == .day || draft.dateMode == .range {
                    DatePicker(draft.dateMode == .day ? "On" : "From", selection: $draft.start, displayedComponents: .date)
                }
                if draft.dateMode == .range {
                    DatePicker("Through", selection: $draft.end, displayedComponents: .date)
                }
                if let error = draft.validation { Text(error).foregroundStyle(.red) }
            }
            if draft.rule != nil {
                Section {
                    Button("Clear rules", role: .destructive) { draft = ReceiptWalletRuleDraft(nil) }
                }
            }
        }
        .navigationTitle("Automatically include")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var storeOptions: [(ReceiptHistoryChoice, String)] {
        let saved = draft.merchants.compactMap { if case .value(let name) = $0 { name } else { nil } }
        return Set(workspace.browseMerchants + saved).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { (.value($0), $0) } + [(.missing, "Merchant missing")]
    }

    private var tagOptions: [(String, String)] {
        let selected = Set(draft.tags.map(ReceiptTags.key))
        let additions = workspace.browseTags.filter { !selected.contains(ReceiptTags.key($0)) }
        return (Array(draft.tags) + additions).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { ($0, $0) }
    }

    private var monthOptions: [String] {
        var options = Set(workspace.browseMonths)
        if case .value(let key) = draft.month { options.insert(key) }
        return options.sorted(by: >)
    }

    private func summary(_ count: Int) -> String { count == 0 ? "Any" : "\(count) selected" }
}

private struct WalletRuleChoiceList<Choice: Hashable>: View {
    let title: String
    let choices: [(id: Choice, title: String)]
    @Binding var selected: Set<Choice>

    var body: some View {
        Group {
            if choices.isEmpty {
                ContentUnavailableView("No tags yet", systemImage: "tag",
                                       description: Text("Add a tag to a receipt to use it in a wallet rule."))
            } else {
                List {
                    Section {
                        ForEach(choices, id: \.id) { choice in
                            Button {
                                if selected.remove(choice.id) == nil { selected.insert(choice.id) }
                            } label: {
                                HStack {
                                    Text(choice.title)
                                    Spacer()
                                    if selected.contains(choice.id) { Image(systemName: "checkmark").accessibilityHidden(true) }
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected.contains(choice.id) ? .isSelected : [])
                        }
                    } footer: {
                        Text("Matches any selection.")
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ReceiptWalletRulePreviewView: View {
    let preview: ReceiptWalletRulePreview

    var body: some View {
        List {
            if preview.added.isEmpty && preview.removed.isEmpty {
                ContentUnavailableView("No receipt changes", systemImage: "checkmark.circle",
                                       description: Text("The current receipts in this wallet will stay the same."))
            }
            if !preview.added.isEmpty { section("Will be added", receipts: preview.added) }
            if !preview.removed.isEmpty { section("Will be removed", receipts: preview.removed) }
        }
        .navigationTitle("Preview changes")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: String, receipts: [ReceiptRecord]) -> some View {
        Section(title) {
            ForEach(receipts, id: \.id) { receipt in
                let fields = receipt.current.fields
                VStack(alignment: .leading, spacing: 4) {
                    Text(fields.merchant ?? "Merchant missing").font(.headline)
                    if let date = ReceiptDateSelection.date(ExactInput.dateText(fields.purchaseDate)) {
                        Text(date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
