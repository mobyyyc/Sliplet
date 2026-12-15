import SwiftUI

struct ReceiptNoteSummary: View {
    let text: String
    let edit: () -> Void

    var body: some View {
        Button(action: edit) {
            HStack(alignment: .top, spacing: 12) {
                SlipGlyph(symbol: "note.text")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Note").font(.subheadline.weight(.semibold))
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "pencil")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .modifier(SlipPanel(radius: 18))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(SlipPress())
        .accessibilityLabel("Receipt note")
        .accessibilityValue(text)
        .accessibilityHint("Opens the note for editing")
        .accessibilityIdentifier("receiptNoteSummary")
    }
}

struct ReceiptNoteEditor: View {
    let save: (String?, String?) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var original: String?
    @State private var text: String
    @State private var saving = false
    @State private var errorMessage: String?

    init(note: String?, save: @escaping (String?, String?) async throws -> Void) {
        _original = State(initialValue: note)
        _text = State(initialValue: note ?? "")
        self.save = save
    }

    private var note: String? { ReceiptOrganization.normalizedNote(text) }
    private var valid: Bool { note.map(ReceiptOrganization.isValidNote) ?? true }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ZStack(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("What was this purchase for?")
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8).padding(.leading, 5)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                        TextEditor(text: $text)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 150)
                            .focused($focused)
                            .accessibilityLabel("Note text")
                            .accessibilityIdentifier("receiptNoteText")
                    }
                } footer: {
                    if !valid {
                        Text("Shorten your note to 500 characters or fewer.").foregroundStyle(.red)
                    } else if let note {
                        Text("\(note.count) / \(ReceiptOrganization.noteCharacterLimit)").monospacedDigit()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                if note != nil {
                    Button("Clear note", role: .destructive) { text = "" }
                        .accessibilityIdentifier("clearReceiptNote")
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.secondary) }
                }
            }
            .disabled(saving)
            .slipEditorScrolling()
            .navigationTitle("Receipt note").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: saveNote)
                        .disabled(saving || !valid || note == original)
                        .accessibilityIdentifier("saveReceiptNote")
                }
            }
        }
        .tint(.primary)
        .interactiveDismissDisabled(saving || note != original)
    }

    private func saveNote() {
        guard !saving, valid, note != original else { return }
        let value = note
        saving = true
        errorMessage = nil
        Task {
            defer { saving = false }
            do {
                try await save(original, value)
                dismiss()
            } catch is CancellationError {
            } catch {
                errorMessage = ReceiptWorkspace.storageMessage(error)
            }
        }
    }
}
