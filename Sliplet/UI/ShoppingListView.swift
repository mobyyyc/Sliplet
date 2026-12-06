import SwiftUI

struct ShoppingListView: View {
    let workspace: ReceiptWorkspace
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var list: ShoppingList?
    @State private var loadingFailed = false
    @State private var saving = false
    @State private var saveFailed = false
    @State private var editor: Draft?
    @State private var removedItem: (item: ShoppingList.Item, index: Int)?

    private struct Draft: Identifiable {
        let id: UUID
        let isNew: Bool
        var name: String
        var quantity: String

        init(item: ShoppingList.Item? = nil) {
            id = item?.id ?? UUID()
            isNew = item == nil
            name = item?.name ?? ""
            quantity = String(item?.quantity ?? 1)
        }

        var change: ShoppingList.Change? {
            let normalizedDigits = quantity.compactMap { $0.wholeNumberValue.flatMap { (0...9).contains($0) ? String($0) : nil } }
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  normalizedDigits.count == quantity.count,
                  let count = Int(normalizedDigits.joined()), count > 0 else { return nil }
            return isNew ? .insert(.init(id: id, name: name, quantity: count), at: 0)
                : .edit(id: id, name: name, quantity: count)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let list {
                    if list.items.isEmpty {
                        ContentUnavailableView("Your list is empty", systemImage: "checklist",
                                               description: Text("Tap + to add what you need."))
                    } else {
                        itemList(list)
                    }
                } else if loadingFailed {
                    ContentUnavailableView {
                        Label("Shopping list unavailable", systemImage: "exclamationmark.circle")
                    } actions: {
                        Button("Try again") { Task { await load() } }
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Shopping List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .disabled(saving)
                        .accessibilityIdentifier("closeShoppingList")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if let removedItem {
                        Button("Undo removal", systemImage: "arrow.uturn.backward") {
                            save(.insert(removedItem.item, at: removedItem.index)) { self.removedItem = nil }
                        }
                        .disabled(saving)
                        .accessibilityIdentifier("undoShoppingItemRemoval")
                    }
                    Button("Add item", systemImage: "plus") { editor = Draft() }
                        .disabled(list == nil || saving)
                        .accessibilityIdentifier("addShoppingItem")
                }
            }
            .task { await load() }
            .sheet(item: $editor, onDismiss: { saveFailed = false }) { draft in
                ShoppingItemEditor(initial: draft, saving: saving, saveFailed: saveFailed) { change in
                    save(change) { editor = nil }
                }
                .dynamicTypeSize(typeSize)
            }
            .alert("Couldn’t save shopping list", isPresented: Binding(
                get: { saveFailed && editor == nil }, set: { saveFailed = $0 }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try again.")
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func itemList(_ list: ShoppingList) -> some View {
        List {
            Section("To buy") {
                let remaining = list.items.filter { !$0.checked }
                if remaining.isEmpty { Text("Everything is checked").foregroundStyle(.secondary) }
                ForEach(remaining) { item in row(item, in: list) }
            }
            let checked = list.items.filter(\.checked)
            if !checked.isEmpty {
                Section("Checked") {
                    ForEach(checked) { item in row(item, in: list) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .disabled(saving)
    }

    private func row(_ item: ShoppingList.Item, in list: ShoppingList) -> some View {
        HStack(spacing: 8) {
            Button {
                save(.check(id: item.id, checked: !item.checked))
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: item.checked ? "checkmark.circle.fill" : "circle")
                        .font(typeSize.isAccessibilitySize ? .system(size: 28) : .title3)
                        .foregroundStyle(item.checked ? Color.primary : Color.secondary)
                        .accessibilityHidden(true)
                    Text(item.name).font(.body.weight(.medium))
                        .strikethrough(item.checked)
                        .foregroundStyle(item.checked ? .secondary : .primary)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.name)
            .accessibilityValue(item.checked ? "Checked" : "To buy")
            .accessibilityHint(item.checked ? "Mark as to buy" : "Check off this item")
            .accessibilityIdentifier("shoppingItem")

            Button {
                editor = Draft(item: item)
            } label: {
                Text("×\(item.quantity.formatted())")
                    .font((typeSize.isAccessibilitySize ? Font.footnote : .subheadline).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 7)
                    .frame(width: typeSize.isAccessibilitySize ? 64 : 52)
                    .frame(minHeight: 44)
                    .background { Capsule().fill(.quaternary) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Edit \(item.name)")
            .accessibilityValue("Quantity \(item.quantity.formatted())")
            .accessibilityIdentifier("editShoppingItem")
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash") {
                guard let index = list.items.firstIndex(where: { $0.id == item.id }) else { return }
                save(.remove(id: item.id)) { removedItem = (item, index) }
            }
            .tint(.red)
            .accessibilityIdentifier("deleteShoppingItem")
        }
    }

    private func load() async {
        loadingFailed = false
        do { list = try await workspace.loadShoppingList() }
        catch is CancellationError {}
        catch { loadingFailed = true }
    }

    private func save(_ change: ShoppingList.Change, onSuccess: @escaping () -> Void = {}) {
        guard !saving else { return }
        saveFailed = false
        saving = true
        Task {
            defer { saving = false }
            do {
                let updated = try await workspace.changeShoppingList(change)
                withAnimation(ReceiptAccessibility.reduceMotion(systemReduceMotion) ? nil : .easeInOut(duration: 0.20)) {
                    list = updated
                    onSuccess()
                }
            } catch is CancellationError {}
            catch { saveFailed = true }
        }
    }

    private struct ShoppingItemEditor: View {
        @Environment(\.dismiss) private var dismiss
        @State var draft: Draft
        let saving: Bool
        let saveFailed: Bool
        let save: (ShoppingList.Change) -> Void

        init(initial: Draft, saving: Bool, saveFailed: Bool, save: @escaping (ShoppingList.Change) -> Void) {
            _draft = State(initialValue: initial)
            self.saving = saving
            self.saveFailed = saveFailed
            self.save = save
        }

        var body: some View {
            NavigationStack {
                Form {
                    TextField("Item name", text: $draft.name)
                        .accessibilityIdentifier("shoppingItemName")
                    LabeledContent("Quantity") {
                        TextField("Quantity", text: $draft.quantity)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Quantity")
                            .accessibilityIdentifier("shoppingItemQuantity")
                    }
                    if saveFailed {
                        Section {
                            Text("Couldn’t save item. Try again.").foregroundStyle(.red)
                        }
                    }
                }
                .labeledContentStyle(ReceiptAdaptiveLabeledContentStyle())
                .disabled(saving)
                .navigationTitle(draft.isNew ? "Add Item" : "Edit Item")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }.disabled(saving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(draft.isNew ? "Add" : "Save") {
                            if let change = draft.change { save(change) }
                        }
                        .disabled(saving || draft.change == nil)
                        .accessibilityIdentifier("saveShoppingItem")
                    }
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }
}
