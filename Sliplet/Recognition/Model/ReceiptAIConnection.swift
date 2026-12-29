import Foundation
import Observation

enum ReceiptAIError: String, Error, Codable, Sendable, Equatable {
    case invalidKey, accessDenied, modelUnavailable, rateOrQuotaLimit, billingRequired, offline, serviceUnavailable, timedOut, invalidResponse, secureStorage
    var invalidatesConnection: Bool {
        switch self {
        case .invalidKey, .accessDenied, .modelUnavailable, .billingRequired, .secureStorage: true
        case .rateOrQuotaLimit, .offline, .serviceUnavailable, .timedOut, .invalidResponse: false
        }
    }

    var message: String {
        switch self {
        case .invalidKey: String(localized: "The key was rejected. Check or replace it in your provider’s console.")
        case .accessDenied: String(localized: "This project cannot access the model. Check permissions and availability in your provider’s console.")
        case .modelUnavailable: String(localized: "This model is unavailable for your account. Local recognition still works.")
        case .rateOrQuotaLimit: String(localized: "A rate or allowance limit was reached. Check your provider’s console before trying again.")
        case .billingRequired: String(localized: "The provider requires billing or an account change. Sliplet has not enabled billing.")
        case .offline: String(localized: "No connection. Check your internet access and try again.")
        case .serviceUnavailable: String(localized: "The provider could not complete the request. Try again later.")
        case .timedOut: String(localized: "The connection test timed out. You can try again.")
        case .invalidResponse: String(localized: "No complete reply to the test image. Check the model and API format.")
        case .secureStorage: String(localized: "Secure key storage is unavailable. Unlock your device and try again.")
        }
    }
}
extension ReceiptAIConnectionTesting {
    func models(provider: ReceiptCloudProvider, credential: ReceiptAICredential) async throws -> [ReceiptAIModel] { [] }
}

protocol ReceiptAIConnectionTesting: Sendable {
    func models(provider: ReceiptCloudProvider, credential: ReceiptAICredential) async throws -> [ReceiptAIModel]
    func verify(key: String, model: ReceiptAIModel, endpoint: ReceiptCustomEndpoint?) async throws
}

/// Preferences contain only nonsecret metadata. A random credential ID binds checks
/// and consent to the exact Keychain record, including across app reinstalls/restores.
@MainActor @Observable final class ReceiptAIConnection {
    struct Preferences: Codable {
        var credentialID: UUID?
        var model: ReceiptAIModel = .flashLite
        var checkedAt: Date?
        var lastFailure: ReceiptAIError?
        var privacyVersion: Int?
        var enabled = false
        var verifiedModels: [ReceiptAIModel]?
    }
    enum Status: Equatable { case disconnected, unverified, checking, verified, failed(ReceiptAIError) }
    static let privacyVersion = 1
    private(set) var status: Status = .disconnected
    private(set) var hasKey = false
    private(set) var preferences = Preferences()
    private(set) var replacementError: ReceiptAIError?
    private(set) var message: String?
    @ObservationIgnored private let stores: [ReceiptCloudProvider: any ReceiptAIKeyStore]
    private var keys: any ReceiptAIKeyStore { stores[provider]! }
    private(set) var endpoint: ReceiptCustomEndpoint?
    private(set) var photoModel: ReceiptAIModel?
    var activeModel: ReceiptAIModel { photoModel ?? preferences.model }
    func displayTitle(_ model: ReceiptAIModel) -> String {
        model == .custom ? endpoint?.model ?? model.title : model.title
    }
    var modelTitle: String { displayTitle(activeModel) }
    private(set) var catalog: [ReceiptAIModel] = []
    private(set) var fetchingModels = false
    private(set) var catalogFailed = false
    @ObservationIgnored private var catalogJob: Task<Void, Never>?

    var modelOptions: [ReceiptAIModel] {
        var seen = Set<ReceiptAIModel>()
        return (ReceiptAIModel.presets + [preferences.model] + (preferences.verifiedModels ?? []) + catalog)
            .filter { $0.provider == provider && seen.insert($0).inserted }
    }

    func refreshModels() {
        guard !checking, !fetchingModels, hasKey,
              let credential = try? keys.load(), credential.id == preferences.credentialID,
              credential.endpoint == endpoint else { return }
        fetchingModels = true
        catalogFailed = false
        let source = provider, tester = tester
        catalogJob = Task { [weak self] in
            let result = try? await tester.models(provider: source, credential: credential)
            guard !Task.isCancelled, let self, self.provider == source,
                  self.preferences.credentialID == credential.id else { return }
            self.fetchingModels = false
            self.catalogFailed = result?.isEmpty != false
            if let result, !result.isEmpty { self.catalog = result }
        }
    }

    private func saved(_ source: ReceiptCloudProvider) -> Preferences? {
        if source == provider { return preferences }
        guard let data = defaults.data(forKey: "ai.\(source.rawValue).connection.v1"),
              let value = try? JSONDecoder().decode(Preferences.self, from: data),
              value.model.provider == source else { return nil }
        return value
    }

    // Summarize the same providers offered by the photo reader menu.
    // Browsing an unconfigured provider must not hide another usable connection.
    var providerOverview: String {
        let sources = ReceiptCloudProvider.allCases
        let count = sources.count { !readyModels($0).isEmpty }
        if count > 0 { return String(localized: "\(count) ready") }
        if checking { return settingsSummary }
        if case .failed = status { return settingsSummary }
        let configured = sources.compactMap(saved).filter { $0.credentialID != nil }
        if status == .unverified || configured.contains(where: { $0.lastFailure != nil || $0.checkedAt == nil }) {
            return String(localized: "Needs attention")
        }
        return configured.isEmpty ? String(localized: "Not connected") : String(localized: "Off")
    }

    func readyModels(_ source: ReceiptCloudProvider) -> [ReceiptAIModel] {
        guard let value = saved(source), value.enabled, value.credentialID != nil,
              value.privacyVersion == Self.privacyVersion, value.lastFailure == nil,
              value.checkedAt != nil, source != provider || canUseAI else { return [] }
        return [value.model] + (value.verifiedModels ?? []).filter { $0.provider == source && $0 != value.model }
    }

    // Prepare the optional cloud shortcut without choosing it for this photo.
    func beginPhoto() {
        photoModel = nil
        guard !canUseAI else { return }
        let source = ReceiptCloudProvider.allCases.first(where: { !readyModels($0).isEmpty })
        if let source, source != provider {
            cancel()
            loadProvider(source)
        }
    }

    func chooseForPhoto(_ model: ReceiptAIModel) {
        guard readyModels(model.provider).contains(model) else { return }
        if provider != model.provider {
            cancel()
            loadProvider(model.provider)
        }
        guard readyModels(provider).contains(model) else { return }
        photoModel = model
    }

    func endPhoto() {
        photoModel = nil
        let selected = defaults.string(forKey: "ai.selectedProvider").flatMap(ReceiptCloudProvider.init(rawValue:)) ?? .gemini
        if selected != provider {
            cancel()
            loadProvider(selected)
        }
    }

    var destination: String { endpoint?.url.host ?? provider.name }
    var provider: ReceiptCloudProvider { preferences.model.provider }
    @ObservationIgnored private let tester: any ReceiptAIConnectionTesting
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var operation = UUID()
    private var preferencesKey: String { "ai.\(provider.rawValue).connection.v1" }
    var checking: Bool { status == .checking }
    var privacyConfirmed: Bool { preferences.privacyVersion == Self.privacyVersion }
    var enabled: Bool { preferences.enabled && hasKey && privacyConfirmed }
    var canUseAI: Bool { enabled && status == .verified }
    var settingsSummary: String {
        switch status {
        case .disconnected: String(localized: "Not connected")
        case .checking: String(localized: "Checking…")
        case .unverified: String(localized: "Model needs verification")
        case .failed: String(localized: "Needs attention")
        case .verified: canUseAI ? String(localized: "Ready") : String(localized: "Off")
        }
    }
    var statusText: String {
        switch status {
        case .disconnected: String(localized: "Not connected")
        case .unverified: String(localized: "Not verified")
        case .checking: String(localized: "Testing connection…")
        case .verified: enabled ? String(localized: "Ready · last check passed") : String(localized: "Verified · AI disabled")
        case .failed(let error): error.message
        }
    }
    init(keys: any ReceiptAIKeyStore = ReceiptAIKeychain(),
         openAI: any ReceiptAIKeyStore = ReceiptAIKeychain(service: "com.sliplet.ai.openai"),
         anthropic: any ReceiptAIKeyStore = ReceiptAIKeychain(service: "com.sliplet.ai.anthropic"),
         custom: any ReceiptAIKeyStore = ReceiptAIKeychain(service: "com.sliplet.ai.custom"),
         tester: any ReceiptAIConnectionTesting = ReceiptCloudConnectionTest(), defaults: UserDefaults = .standard) {
        self.stores = [.gemini: keys, .openAI: openAI, .anthropic: anthropic, .custom: custom]; self.tester = tester; self.defaults = defaults
        let selected = defaults.string(forKey: "ai.selectedProvider").flatMap(ReceiptCloudProvider.init(rawValue:)) ?? .gemini
        defaults.removeObject(forKey: "ai.photoDefault") // Retired per-device reader preference.
        loadProvider(selected)
    }
    func selectProvider(_ next: ReceiptCloudProvider) {
        guard next != provider else { return }
        cancel()
        replacementError = nil
        message = nil
        loadProvider(next)
        defaults.set(next.rawValue, forKey: "ai.selectedProvider")
    }
    private func loadProvider(_ next: ReceiptCloudProvider) {
        endpoint = nil
        catalog = []
        catalogFailed = false
        photoModel = nil
        message = nil
        replacementError = nil
        hasKey = false
        status = .disconnected
        preferences = Preferences(model: next.defaultModel)
        if let data = defaults.data(forKey: preferencesKey),
           let saved = try? JSONDecoder().decode(Preferences.self, from: data), saved.model.provider == next {
            preferences = saved
        }
        let defaultMigrationKey = "ai.gemini.didAdoptFlashLiteDefault"
        if next == .gemini && !defaults.bool(forKey: defaultMigrationKey) {
            changeModel(.flashLite)
            defaults.set(true, forKey: defaultMigrationKey)
        }
        reload()
    }
    private func persist() { if let data = try? JSONEncoder().encode(preferences) { defaults.set(data, forKey: preferencesKey) } }
    func reload() {
        guard !checking else { return }
        do {
            guard let credential = try keys.load() else {
                endpoint = nil; hasKey = false; preferences = Preferences(model: preferences.model); persist(); status = .disconnected; return
            }
            guard (credential.endpoint != nil) == (provider == .custom) else { throw ReceiptAIError.secureStorage }
            endpoint = credential.endpoint
            hasKey = true
            if preferences.credentialID != credential.id {
                photoModel = nil
                catalog = []
                preferences = Preferences(model: provider == .custom ? .custom : preferences.model)
                persist()
            }
            // Last success is historical; do not infer present provider availability.
            status = savedStatus
        } catch { status = .failed(.secureStorage); preferences.enabled = false; persist() }
    }
    private var savedStatus: Status {
        if let failure = preferences.lastFailure { return .failed(failure) }
        if !hasKey { return .disconnected }
        return preferences.checkedAt == nil ? .unverified : .verified
    }

    var settingsActionTitle: String {
        if !hasKey && status != .failed(.secureStorage) { return "Connect \(provider.title)" }
        if status == .verified { return canUseAI ? "Manage" : "Turn on AI" }
        return "AI settings"
    }

    func clearReplacementFeedback() {
        if replacementError != nil && !hasKey { status = .disconnected }
        replacementError = nil
        message = nil
    }

    /// Re-read Keychain at explicit send time, never cache a developer or old key.
    func uploadCredential() throws -> ReceiptAICredential {
        guard canUseAI, readyModels(provider).contains(activeModel) else { throw ReceiptAIError.secureStorage }
        do {
            guard let credential = try keys.load(), credential.id == preferences.credentialID, credential.endpoint == endpoint else {
                reload(); throw ReceiptAIError.secureStorage
            }
            return credential
        } catch {
            reload()
            throw ReceiptAIError.secureStorage
        }
    }
    func recordUploadFailure(_ error: ReceiptAIError, credentialID: UUID) {
        guard preferences.credentialID == credentialID else { return }
        if error == .modelUnavailable, let temporary = photoModel, temporary != preferences.model {
            preferences.verifiedModels?.removeAll { $0 == temporary }
            photoModel = nil
            persist()
            return
        }
        if error.invalidatesConnection {
            preferences.lastFailure = error; preferences.enabled = false; status = .failed(error); persist()
        }
    }
    func setPrivacyConfirmed(_ value: Bool) {
        preferences.privacyVersion = value ? Self.privacyVersion : nil
        if !value { setEnabled(false) }
        persist()
    }
    func setEnabled(_ value: Bool) {
        if !value { cancel(); photoModel = nil; preferences.enabled = false; persist(); return }
        guard hasKey, status == .verified, preferences.checkedAt != nil, privacyConfirmed else { return }
        preferences.enabled = true; persist()
    }
    func changeModel(_ model: ReceiptAIModel) {
        guard model.provider == provider, model != preferences.model else { return }
        cancel()
        if preferences.checkedAt != nil && preferences.lastFailure == nil {
            rememberVerified(preferences.model)
        }
        photoModel = nil
        preferences.model = model
        preferences.checkedAt = nil
        preferences.lastFailure = nil
        preferences.enabled = false
        replacementError = nil
        message = nil
        status = hasKey ? .unverified : .disconnected; persist()
    }
    private func rememberVerified(_ model: ReceiptAIModel) {
        var previous = preferences.verifiedModels ?? []
        if !previous.contains(model) { previous.append(model) }
        preferences.verifiedModels = previous
    }
    func cancel() {
        catalogJob?.cancel()
        catalogJob = nil
        fetchingModels = false
        operation = UUID(); job?.cancel(); job = nil
        if checking { status = savedStatus }
    }
    func disconnect() {
        cancel(); replacementError = nil; message = nil
        preferences.enabled = false; preferences.checkedAt = nil; preferences.privacyVersion = nil; persist()
        do { try keys.delete(); catalog = []; photoModel = nil; endpoint = nil; hasKey = false; preferences = Preferences(model: provider.defaultModel); persist(); status = .disconnected; message = "Key removed from this device. Revoke it separately in your provider’s console if needed." }
        catch { status = .failed(.secureStorage) }
    }
    /// Candidate replacements remain only in memory until verification succeeds.
    func verify(replacement: String? = nil, customEndpoint: ReceiptCustomEndpoint? = nil) {
        guard !checking else { return }
        let credential: ReceiptAICredential
        do {
            if let replacement {
                let key = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
                guard (provider == .custom) == (customEndpoint != nil) else { return }
                let minimum = provider == .custom ? 1 : 16
                guard (minimum...512).contains(key.utf8.count), key.utf8.allSatisfy({ (33...126).contains($0) }) else { replacementError = .invalidKey; return }
                credential = .init(id: UUID(), key: key, endpoint: customEndpoint)
            } else {
                guard let stored = try keys.load() else { status = .disconnected; hasKey = false; return }
                guard stored.endpoint == endpoint, (provider == .custom) == (endpoint != nil)
                else { throw ReceiptAIError.secureStorage }
                credential = stored
            }
        } catch { status = .failed(.secureStorage); return }
        let replacing = replacement != nil, previousStatus = status
        cancel(); let token = operation, original = preferences.model
        let model = replacing && provider == .custom ? ReceiptAIModel.custom : original
        status = .checking; replacementError = nil; message = nil
        let tester = tester
        job = Task { [weak self] in
            do {
                try await tester.verify(key: credential.key, model: model, endpoint: credential.endpoint)
                try Task.checkCancellation()
                guard let self, self.operation == token, self.preferences.model == original else { return }
                if replacing { try self.keys.save(credential); self.endpoint = credential.endpoint }
                if replacing || self.preferences.credentialID != credential.id {
                    self.photoModel = nil
                    self.catalog = []
                    self.preferences.verifiedModels = nil
                    self.preferences.privacyVersion = nil; self.preferences.enabled = false
                }
                self.preferences.model = model
                self.rememberVerified(model)
                self.preferences.credentialID = credential.id; self.preferences.checkedAt = Date(); self.preferences.lastFailure = nil
                self.hasKey = true; self.status = .verified; self.persist(); self.job = nil
                self.refreshModels()
            } catch is CancellationError {
                guard let self, self.operation == token else { return }
                self.cancel()
            }
            catch {
                guard let self, !Task.isCancelled, self.operation == token else { return }
                let safe = error as? ReceiptAIError ?? .serviceUnavailable
                if replacing && self.hasKey {
                    self.status = previousStatus; self.replacementError = safe
                    self.message = "The replacement was not saved. Your existing connection is unchanged."
                } else if !replacing && previousStatus == .verified && !safe.invalidatesConnection,
                          self.preferences.credentialID == credential.id {
                    self.status = .verified
                    self.message = safe.message + " Your last verified connection is still saved."
                } else if replacing {
                    self.status = .failed(safe)
                    self.replacementError = safe
                } else {
                    self.status = .failed(safe); self.preferences.lastFailure = safe; self.preferences.enabled = false; self.persist()
                }
                self.job = nil
            }
        }
    }
}
