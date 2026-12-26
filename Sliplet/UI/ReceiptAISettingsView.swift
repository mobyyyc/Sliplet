import SwiftUI

struct ReceiptExternalLink: View {
    let title: LocalizedStringKey
    let destination: URL

    var body: some View {
        Link(destination: destination) {
            HStack(spacing: 6) {
                Text(title)
                Image(systemName: "arrow.up.right.square")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHint("Opens in your browser")
    }
}

struct ReceiptAISettingsView: View {
    @Bindable var connection: ReceiptAIConnection
    let privacyCovered: Bool
    private var provider: ReceiptCloudProvider { connection.provider }
    @State private var address = ""
    @State private var modelName = ""
    private var proposed: ReceiptCustomEndpoint? { ReceiptCustomEndpoint(address: address, model: modelName) }
    @State private var key = ""
    @State private var enteringKey = false
    @State private var reviewingTerms = false
    @State private var confirmDisconnect = false
    @State private var choosingModel = false
    @State private var search = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var managing = false
    @FocusState private var keyFocused: Bool

    var body: some View {
        Form {
            if privacyCovered {
                ContentUnavailableView("Unlock to continue", systemImage: "lock")
            } else {
                Section {
                    Picker("Default for photos", selection: Binding(
                        get: { connection.defaultProvider }, set: connection.setDefault
                    )) {
                        Text("On device").tag(ReceiptCloudProvider?.none)
                        ForEach(ReceiptCloudProvider.allCases, id: \.self) { source in
                            Text("\(source.title) · \(connection.connectionSummary(source))")
                                .tag(Optional(source))
                                .disabled(connection.readyModels(source).isEmpty)
                        }
                    }
                    .accessibilityIdentifier("defaultPhotoReader")
                } footer: {
                    Text("On device keeps photos on this iPhone. Cloud reading always asks before sending. If unavailable, the main action stays local.")
                }
                Section {
                    Picker("Provider", selection: Binding(get: { provider }, set: { next in
                        resetForm()
                        managing = false
                        connection.selectProvider(next)
                    })) {
                        ForEach(ReceiptCloudProvider.allCases, id: \.self) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .disabled(connection.checking || enteringKey || reviewingTerms)
                    .accessibilityIdentifier("aiProvider")
                }
                connectionSection
                if connection.hasKey && !enteringKey && !reviewingTerms && !connection.checking {
                    managementSection
                }
            }
        }
        .labeledContentStyle(ReceiptAdaptiveLabeledContentStyle())
        .slipEditorScrolling()
        .navigationTitle("AI recognition")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Disconnect \(provider.title)?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Remove key from this device", role: .destructive) { connection.disconnect(); managing = false }
        } message: {
            Text("To revoke the key for other apps or devices, manage it with your provider.")
        }
        .sheet(isPresented: $choosingModel, onDismiss: { search = "" }) {
            modelPicker
        }
        .onAppear { connection.reload() }
        .onDisappear(perform: resetForm)
        .onChange(of: privacyCovered) { _, covered in if covered { resetForm() } }
        .onChange(of: connection.preferences.credentialID) { _, id in
            if enteringKey && id != nil { closeKeyEntry(); managing = false }
        }
    }

    private var modelPicker: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        connection.refreshModels()
                    } label: {
                        HStack {
                            Label("Refresh models", systemImage: "arrow.clockwise")
                            if connection.fetchingModels { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(connection.fetchingModels)
                    if connection.catalogFailed {
                        Text("The server didn’t return a list. Saved models are still available.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Listed models may not read images. Changing the model turns off cloud reading for this provider until you verify it.")
                }
                Section {
                    ForEach(connection.modelOptions.filter {
                        search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.rawValue.localizedCaseInsensitiveContains(search)
                    }) { model in
                        Button {
                            connection.changeModel(model)
                            managing = false
                            choosingModel = false
                        } label: {
                            HStack {
                                Text(connection.displayTitle(model))
                                Spacer()
                                if model == connection.preferences.model {
                                    Image(systemName: "checkmark").accessibilityHidden(true)
                                }
                            }
                        }
                    }
                }
            }
            .onAppear {
                if connection.catalog.isEmpty && !connection.catalogFailed { connection.refreshModels() }
            }
            .navigationTitle("Choose a model")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Search models")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosingModel = false } }
            }
        }
    }

    private var showsConnect: Bool {
        !connection.hasKey && !enteringKey && !reviewingTerms && !connection.checking
            && connection.status != .failed(.secureStorage)
    }

    @ViewBuilder private var connectionSection: some View {
        Section {
            Label(connection.status == .verified && !connection.canUseAI ? "Connected · AI off" : connection.settingsSummary, systemImage: statusIcon)
                .labelStyle(SlipSettingsLabel())
                .font(.headline).padding(.vertical, 4)
                .accessibilityIdentifier("aiConnectionStatus")
            if !enteringKey, let endpoint = connection.endpoint {
                Text(endpoint.url.absoluteString).font(.footnote.monospaced()).textSelection(.enabled)
            }
            if provider != .custom || (connection.hasKey && !enteringKey) {
                LabeledContent("Model", value: connection.displayTitle(connection.preferences.model))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Model")
                    .accessibilityValue(connection.displayTitle(connection.preferences.model))
                    .accessibilityIdentifier("aiCurrentModel")
            }
            if connection.checking {
                ProgressView("Testing connection")
                Button("Cancel check") { connection.cancel() }
            } else if enteringKey {
                keyEntry
            } else if reviewingTerms {
                terms
            } else if !showsConnect {
                nextAction
            }
        } header: {
            HStack(spacing: 6) {
                if let icon = brandIcon {
                    Image(icon).renderingMode(.template).resizable().scaledToFit()
                        .frame(width: 17, height: 17).accessibilityHidden(true)
                }
                Text(provider.attribution)
            }
        } footer: {
            if !showsConnect { connectionFooter }
        }
        if showsConnect {
            Section {
                nextAction
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
            } footer: {
                connectionFooter
            }
            .listSectionSpacing(12)
        }
    }

    private var brandIcon: String? {
        switch provider {
        case .gemini: "GeminiBrand"
        case .openAI: "OpenAIBrand"
        case .anthropic: "ClaudeBrand"
        case .custom: nil
        }
    }

    @ViewBuilder private var connectionFooter: some View {
        Group {
            if let message = feedback {
                Text(message).accessibilityIdentifier("aiConnectionFeedback")
            } else if connection.status == .verified, let date = connection.preferences.checkedAt, !enteringKey {
                Text("Connection test passed at \(date, style: .time) on \(date, style: .date). You approve each image before upload.")
                    .accessibilityIdentifier("aiConnectionPassed")
            } else if !connection.hasKey && !enteringKey && !connection.checking {
                Text("Use your own API key to read receipts. On-device reading is always available.")
            } else if connection.canUseAI {
                Text("You approve each receipt image before Sliplet sends it to \(connection.destination).")
            }
        }
    }

    @ViewBuilder private var nextAction: some View {
        if connection.status == .failed(.secureStorage) {
            Button("Check secure storage", action: connection.reload)
        } else if !connection.hasKey {
            Button { beginEntry() } label: {
                Label("Connect \(provider.title)", systemImage: "key").frame(maxWidth: .infinity)
            }
                .buttonStyle(ReceiptProminentStyle())
                .accessibilityIdentifier("connectGemini")
        } else if connection.status == .failed(.invalidKey) {
            Button(provider == .custom ? "Edit connection" : "Replace key") { beginEntry() }
                .accessibilityIdentifier("replaceGeminiKey")
        } else if connection.status != .verified {
            if (connection.status == .failed(.modelUnavailable) || connection.status == .failed(.accessDenied)) {
                Button("Choose another model") { choosingModel = true }
                    .accessibilityIdentifier("aiModelName")
            } else {
                Button("Test connection") { connection.verify() }
                    .accessibilityIdentifier("verifyAIConnection")
                Text(testDisclosure).font(.footnote).foregroundStyle(.secondary)
            }
        } else if connection.canUseAI {
            Toggle("AI recognition", isOn: Binding(get: { connection.canUseAI }, set: { connection.setEnabled($0) }))
                .tint(.green)
                .accessibilityIdentifier("enableAIRecognition")
        } else {
            Button("Turn on AI recognition") {
                if connection.privacyConfirmed { connection.setEnabled(true) }
                else { reviewingTerms = true }
            }
            .accessibilityIdentifier("turnOnAIRecognition")
        }
    }

    private var keyEntry: some View {
        Group {
            if provider == .custom {
                Text("OpenAI-compatible server").font(.headline)
                Text("Use a vision model that accepts Chat Completions. Enter the HTTPS base URL or the full chat endpoint. Keep API keys out of the URL.")
                    .font(.footnote).foregroundStyle(.secondary)
                TextField("https://example.com/v1", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityLabel("API address").accessibilityIdentifier("customAPIAddress")
                    .onChange(of: address) { _, _ in key = "" }
                TextField("Model ID", text: $modelName)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("customModelName")
                if let proposed {
                    Text(proposed.url.absoluteString).font(.footnote.monospaced())
                        .fixedSize(horizontal: false, vertical: true)
                } else if !address.isEmpty && !modelName.isEmpty {
                    Text("Check the HTTPS address and model ID. Remove spaces, URL credentials, queries and fragments.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            SecureField("\(provider.title) API key", text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($keyFocused)
                .submitLabel(.done)
                .onSubmit { keyFocused = false }
                .privacySensitive()
                .accessibilityIdentifier("geminiAPIKey")
            if let url = provider.keysURL {
                ReceiptExternalLink(title: "Get an API key from \(provider.name)", destination: url)
            }
            Text(testDisclosure).font(.footnote).foregroundStyle(.secondary)
            Button("Test connection and save key") {
                let candidate = key
                clearKey()
                connection.verify(replacement: candidate, customEndpoint: provider == .custom ? proposed : nil)
            }
            .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (provider == .custom && proposed == nil))
            .accessibilityIdentifier("verifyAIConnection")
            Button("Cancel") { closeKeyEntry() }
        }
    }

    private var terms: some View {
        Group {
            Text(provider.notice + " Avoid sending personal or sensitive information.")
                .font(.subheadline)
            if let terms = provider.termsURL { ReceiptExternalLink(title: "\(provider.name) data-use terms", destination: terms) }
            Button("Agree and turn on") {
                connection.setPrivacyConfirmed(true)
                connection.setEnabled(true)
                reviewingTerms = false
            }
            .accessibilityIdentifier("agreeAndEnableAI")
            Button("Cancel") { reviewingTerms = false }
        }
    }

    private var managementSection: some View {
        Section {
            Button {
                withAnimation(ReceiptAccessibility.reduceMotion(reduceMotion) ? nil : .smooth(duration: 0.2)) {
                    managing.toggle()
                }
            } label: {
                HStack {
                    Label("Manage connection", systemImage: "slider.horizontal.3")
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                        .rotationEffect(.degrees(managing ? 90 : 0)).accessibilityHidden(true)
                }.contentShape(Rectangle())
            }
            .accessibilityValue(managing ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("manageAIConnection")
            if managing {
                if connection.status != .failed(.modelUnavailable) && connection.status != .failed(.accessDenied) {
                    Button("Change model") { choosingModel = true }
                        .accessibilityIdentifier("aiModelName")
                }
                if let date = connection.preferences.checkedAt {
                    LabeledContent("Last successful check") { Text(date, format: .dateTime.month().day().hour().minute()) }
                }
                if connection.status == .verified {
                    Button("Test connection") { connection.verify() }
                    Text(testDisclosure).font(.footnote).foregroundStyle(.secondary)
                }
                if connection.status != .failed(.invalidKey) {
                    Button(provider == .custom ? "Edit connection" : "Replace key") { beginEntry() }
                }
                if let usage = provider.usageURL { ReceiptExternalLink(title: "Usage and limits", destination: usage) }
                if let terms = provider.termsURL { ReceiptExternalLink(title: "\(provider.name) data-use terms", destination: terms) }
                Button("Disconnect", role: .destructive) { confirmDisconnect = true }
                    .accessibilityIdentifier("disconnectAI")
            }
        }
    }

    private var feedback: String? {
        if enteringKey, let error = connection.replacementError {
            return connection.hasKey ? error.message + " Your current key is still saved." : error.message
        }
        if case .failed(let error) = connection.status { return error.message }
        return connection.message
    }

    private var testDisclosure: String {
        if provider == .custom {
            let host = enteringKey ? proposed?.url.host : connection.endpoint?.url.host
            return "Verification sends the API key and a small test image to \(host ?? "the selected server"). The model list is requested after verification. Only use a server you trust. API charges may apply."
        }
        return "Verification sends one small test image to \(provider.name) using your API allowance. The model list is requested after verification. API charges may apply. Your receipts stay on this device during the test."
    }

    private var statusIcon: String {
        switch connection.status {
        case .disconnected: "link"
        case .unverified: "checkmark.shield"
        case .checking: "hourglass"
        case .verified: connection.canUseAI ? "checkmark.circle" : "pause.circle"
        case .failed: "exclamationmark.circle"
        }
    }

    private func beginEntry() {
        address = connection.endpoint?.url.absoluteString ?? ""
        modelName = connection.endpoint?.model ?? ""
        enteringKey = true
    }

    private func clearKey() { key = ""; keyFocused = false }
    private func closeKeyEntry() { clearKey(); address = ""; modelName = ""; enteringKey = false; connection.clearReplacementFeedback() }

    private func resetForm() {
        closeKeyEntry()
        reviewingTerms = false
        confirmDisconnect = false
        choosingModel = false
        connection.cancel()
    }
}
