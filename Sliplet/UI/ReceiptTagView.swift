import SwiftUI

struct ReceiptTagSummary: View {
    let tags: [String]
    let edit: () -> Void

    var body: some View {
        Button(action: edit) {
            HStack(alignment: .top, spacing: 12) {
                SlipGlyph(symbol: "tag")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tags").font(.subheadline.weight(.semibold))
                    Text(tags.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "pencil")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(minHeight: 44)
            .modifier(SlipPanel(radius: 18))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(SlipPress())
        .accessibilityLabel("Receipt tags")
        .accessibilityValue(tags.joined(separator: ", "))
        .accessibilityHint("Opens the tag editor")
        .accessibilityIdentifier("receiptTagSummary")
    }
}

struct ReceiptTagEditor: View {
    let available: [String]
    let receiptCount: Int?
    let save: ([String], [String]) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editingName: Bool
    @State private var original: [String]
    @State private var selected: [String]
    @State private var created: [String] = []
    @State private var name = ""
    @State private var saving = false
    @State private var errorMessage: String?

    init(tags: [String], available: [String], receiptCount: Int? = nil,
         save: @escaping ([String], [String]) async throws -> Void) {
        self.available = available
        self.receiptCount = receiptCount
        self.save = save
        _original = State(initialValue: tags)
        _selected = State(initialValue: tags)
    }

    private var choices: [String] {
        ReceiptTags.uniqueNames(available + original + created).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }

    private var newName: String { ReceiptTags.name(name) }
    private var selectedKeys: Set<String> { Set(selected.map(ReceiptTags.key)) }
    private var atLimit: Bool { selected.count == ReceiptTags.maximumPerReceipt }
    private var canAdd: Bool {
        !atLimit && ReceiptTags.validName(newName) && !selectedKeys.contains(ReceiptTags.key(newName))
    }

    private var canSave: Bool {
        (newName.isEmpty || canAdd) && (selected != original || canAdd)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("New tag", text: $name)
                            .textInputAutocapitalization(.sentences)
                            .submitLabel(.done)
                            .onSubmit(add)
                            .focused($editingName)
                            .accessibilityIdentifier("receiptNewTag")
                        Button("Add", action: add)
                            .buttonStyle(.borderless)
                            .disabled(!canAdd)
                            .accessibilityIdentifier("addReceiptTag")
                    }
                } header: {
                    if let receiptCount {
                        Text(receiptCount == 1 ? "1 receipt selected" : "\(receiptCount) receipts selected")
                    }
                } footer: {
                    if atLimit {
                        Text("A receipt can have up to \(ReceiptTags.maximumPerReceipt) tags.")
                    } else if !newName.isEmpty && !ReceiptTags.validName(newName) {
                        Text("Use a tag name up to \(ReceiptTags.maximumNameLength) characters.")
                    } else if !newName.isEmpty && selectedKeys.contains(ReceiptTags.key(newName)) {
                        Text("This tag is already selected.")
                    }
                }
                if !choices.isEmpty {
                    Section("Tags") {
                        ForEach(choices, id: \.self) { tag in
                            let isSelected = selectedKeys.contains(ReceiptTags.key(tag))
                            Button { toggle(tag) } label: {
                                HStack {
                                    Text(tag)
                                    Spacer(minLength: 12)
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(isSelected ? .primary : .tertiary).accessibilityHidden(true)
                                }
                                .contentShape(Rectangle())
                            }
                            .foregroundStyle(.primary)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .disabled(atLimit && !isSelected)
                        }
                    }
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.secondary) }
                }
            }
            .disabled(saving)
            .slipEditorScrolling()
            .navigationTitle(receiptCount == nil ? "Receipt tags" : "Add tags").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(receiptCount == nil ? "Save" : "Apply", action: saveTags)
                        .disabled(saving || !canSave)
                        .accessibilityIdentifier("saveReceiptTags")
                }
            }
        }
        .tint(.primary)
        .interactiveDismissDisabled(saving || selected != original || !newName.isEmpty)
    }

    private func add() {
        guard canAdd else { return }
        let key = ReceiptTags.key(newName)
        let tag = choices.first { ReceiptTags.key($0) == key } ?? newName
        if !choices.contains(tag) { created.append(tag) }
        selected.append(tag)
        name = ""
        editingName = false
    }

    private func toggle(_ tag: String) {
        let key = ReceiptTags.key(tag)
        if let index = selected.firstIndex(where: { ReceiptTags.key($0) == key }) {
            selected.remove(at: index)
        } else if !atLimit {
            selected.append(tag)
        }
    }

    private func saveTags() {
        guard !saving, canSave else { return }
        if canAdd { add() }
        guard selected != original else { return }
        let tags = selected
        saving = true
        errorMessage = nil
        Task {
            defer { saving = false }
            do {
                try await save(original, tags)
                dismiss()
            } catch is CancellationError {
            } catch {
                errorMessage = (error as? ReceiptBulkTagError)?.errorDescription ?? ReceiptWorkspace.storageMessage(error)
            }
        }
    }
}
