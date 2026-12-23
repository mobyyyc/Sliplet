import Foundation
import Observation

enum ReceiptAIModel: String, Codable, CaseIterable, Identifiable, Sendable {
    case flash = "gemini-3.6-flash"
    case flashLite = "gemini-3.5-flash-lite"

    case custom = "openai-compatible"
    case mini = "gpt-5-mini"
    case haiku = "claude-haiku-4-5-20251001"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .custom: "Custom model"
        case .mini: "GPT-5 mini"
        case .haiku: "Claude Haiku 4.5"
        case .flash: "Gemini 3.6 Flash"
        case .flashLite: "Gemini 3.5 Flash-Lite"
        }
    }
}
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
        case .invalidKey: "The key was rejected. Check or replace it in your provider’s console."
        case .accessDenied: "This project cannot access the model. Check permissions and availability in your provider’s console."
        case .modelUnavailable: "This model is unavailable for your account. Local recognition still works."
        case .rateOrQuotaLimit: "A rate or allowance limit was reached. Check your provider’s console before trying again."
        case .billingRequired: "The provider requires billing or an account change. Sliplet has not enabled billing."
        case .offline: "No connection. Check your internet access and try again."
        case .serviceUnavailable: "The provider could not complete the request. Try again later."
        case .timedOut: "The connection test timed out. You can try again."
        case .invalidResponse: "The model did not pass the fictional image check. It has not been verified."
        case .secureStorage: "Secure key storage is unavailable. Unlock your device and try again."
        }
    }
}
protocol ReceiptAIConnectionTesting: Sendable {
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
    var modelTitle: String { endpoint?.model ?? preferences.model.title }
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
        case .disconnected: "Not connected"
        case .checking: "Checking…"
        case .unverified: "Model needs verification"
        case .failed: "Needs attention"
        case .verified: canUseAI ? "Ready" : "Off"
        }
    }
    var statusText: String {
        switch status {
        case .disconnected: "Not connected"
        case .unverified: "Not verified"
        case .checking: "Checking fictional image…"
        case .verified: enabled ? "Ready · last check passed" : "Verified · AI disabled"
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
            if preferences.credentialID != credential.id { preferences = Preferences(model: preferences.model); persist() }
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
        guard canUseAI else { throw ReceiptAIError.secureStorage }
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
        if !value { cancel(); preferences.enabled = false; persist(); return }
        guard hasKey, status == .verified, preferences.checkedAt != nil, privacyConfirmed else { return }
        preferences.enabled = true; persist()
    }
    func changeModel(_ model: ReceiptAIModel) {
        guard model.provider == provider, model != preferences.model else { return }
        cancel()
        preferences.model = model
        preferences.checkedAt = nil
        preferences.lastFailure = nil
        preferences.enabled = false
        replacementError = nil
        message = nil
        status = hasKey ? .unverified : .disconnected; persist()
    }
    func cancel() {
        operation = UUID(); job?.cancel(); job = nil
        if checking { status = savedStatus }
    }
    func disconnect() {
        cancel(); replacementError = nil; message = nil
        preferences.enabled = false; preferences.checkedAt = nil; preferences.privacyVersion = nil; persist()
        do { try keys.delete(); endpoint = nil; hasKey = false; preferences = Preferences(model: provider.defaultModel); persist(); status = .disconnected; message = "Key removed from this device. Revoke it separately in your provider’s console if needed." }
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
        cancel(); let token = operation, model = preferences.model
        status = .checking; replacementError = nil; message = nil
        let tester = tester
        job = Task { [weak self] in
            do {
                try await tester.verify(key: credential.key, model: model, endpoint: credential.endpoint)
                try Task.checkCancellation()
                guard let self, self.operation == token, self.preferences.model == model else { return }
                if replacing { try self.keys.save(credential); self.endpoint = credential.endpoint }
                if replacing || self.preferences.credentialID != credential.id {
                    self.preferences.privacyVersion = nil; self.preferences.enabled = false
                }
                self.preferences.credentialID = credential.id; self.preferences.checkedAt = Date(); self.preferences.lastFailure = nil
                self.hasKey = true; self.status = .verified; self.persist(); self.job = nil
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
