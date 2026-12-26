import XCTest
import Security
@testable import Sliplet

private final class AIKeys: ReceiptAIKeyStore, @unchecked Sendable {
    let lock = NSLock()
    private var record: ReceiptAICredential?
    var failSave = false
    var failDelete = false
    func load() throws -> ReceiptAICredential? { lock.withLock { record } }
    func save(_ credential: ReceiptAICredential) throws {
        try lock.withLock { if failSave { throw ReceiptAIError.secureStorage }; record = credential }
    }
    func delete() throws { try lock.withLock { if failDelete { throw ReceiptAIError.secureStorage }; record = nil } }
}
private struct AITester: ReceiptAIConnectionTesting {
    let body: @Sendable (String) async throws -> Void
    func verify(key: String, model: ReceiptAIModel, endpoint: ReceiptCustomEndpoint?) async throws { try await body(key) }
}
@MainActor final class ReceiptAIConnectionTests: XCTestCase {
    let first = "FICTIONAL_KEY_FIRST_NOT_REAL"
    let second = "FICTIONAL_KEY_SECOND_NOT_REAL"
    func defaults() -> UserDefaults {
        let suite = "P804-\(UUID())"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite)!
    }
    func wait(_ condition: @escaping @MainActor () -> Bool) async throws {
        for _ in 0..<200 { if condition() { return }; try await Task.sleep(for: .milliseconds(10)) }
        XCTFail("Connection did not finish")
    }
    func connect(_ model: ReceiptAIConnection, key: String) async throws {
        model.verify(replacement: key); try await wait { !model.checking }
    }
    func testVerificationConsentAndEnableAreSeparateAndSurviveRestart() async throws {
        let keys = AIKeys(), defaults = defaults(), tester = AITester { _ in }
        let c = ReceiptAIConnection(keys: keys, tester: tester, defaults: defaults)
        XCTAssertEqual(c.status, .disconnected)
        XCTAssertEqual(c.preferences.model, .flashLite)
        XCTAssertEqual(c.settingsSummary, "Not connected")
        try await connect(c, key: first)
        XCTAssertEqual(c.status, .verified); XCTAssertFalse(c.enabled); XCTAssertFalse(c.privacyConfirmed)
        XCTAssertEqual(c.settingsSummary, "Off")
        c.setEnabled(true); XCTAssertFalse(c.enabled)
        c.setPrivacyConfirmed(true); c.setEnabled(true); XCTAssertTrue(c.enabled)
        let reopened = ReceiptAIConnection(keys: keys, tester: tester, defaults: defaults)
        XCTAssertTrue(reopened.enabled); XCTAssertNotNil(reopened.preferences.checkedAt)
        XCTAssertEqual(reopened.settingsSummary, "Ready")
        let values = defaults.dictionaryRepresentation()
        XCTAssertFalse(String(describing: values).contains(first))
        c.setEnabled(false); XCTAssertNotNil(try keys.load()); XCTAssertFalse(c.enabled)
    }
    func testModelSwitchRequiresVerificationAndKeepsSavedKey() async throws {
        let keys = AIKeys()
        let defaults = defaults()
        let tester = AITester { _ in }
        let connection = ReceiptAIConnection(keys: keys, tester: tester, defaults: defaults)
        try await connect(connection, key: first)
        connection.setPrivacyConfirmed(true)
        connection.setEnabled(true)
        let credential = try keys.load()
        connection.changeModel(.flash)
        XCTAssertFalse(connection.canUseAI)
        XCTAssertEqual(connection.status, .unverified)
        XCTAssertEqual(try keys.load()?.id, credential?.id)
        let reopened = ReceiptAIConnection(keys: keys, tester: tester, defaults: defaults)
        XCTAssertEqual(reopened.preferences.model, .flash)
        reopened.verify()
        try await wait { !reopened.checking }
        reopened.setEnabled(true)
        XCTAssertTrue(reopened.canUseAI)
        XCTAssertEqual(try reopened.uploadCredential().id, credential?.id)
    }

    func testUpgradeMigratesPreviouslyVerifiedFlashAndKeepsItsKey() throws {
        let keys = AIKeys()
        let defaults = defaults()
        let credential = ReceiptAICredential(id: UUID(), key: first)
        try keys.save(credential)
        let legacy = ReceiptAIConnection.Preferences(credentialID: credential.id, model: .flash,
                                                      checkedAt: Date(), privacyVersion: ReceiptAIConnection.privacyVersion,
                                                      enabled: true)
        defaults.set(try JSONEncoder().encode(legacy), forKey: "ai.gemini.connection.v1")

        let upgraded = ReceiptAIConnection(keys: keys, tester: AITester { _ in }, defaults: defaults)
        XCTAssertEqual(upgraded.preferences.model, .flashLite)
        XCTAssertEqual(upgraded.status, .unverified)
        XCTAssertFalse(upgraded.canUseAI)
        XCTAssertTrue(upgraded.privacyConfirmed)
        XCTAssertEqual(try keys.load()?.id, credential.id)

        upgraded.changeModel(.flash)
        let reopened = ReceiptAIConnection(keys: keys, tester: AITester { _ in }, defaults: defaults)
        XCTAssertEqual(reopened.preferences.model, .flash)
    }

    func testFailedReplacementPreservesWorkingKeyAndConsent() async throws {
        let cKeys = AIKeys(), d = defaults()
        let c = ReceiptAIConnection(keys: cKeys, tester: AITester { if $0.contains("SECOND") { throw ReceiptAIError.invalidKey } }, defaults: d)
        try await connect(c, key: first); c.setPrivacyConfirmed(true); c.setEnabled(true)
        let id = try cKeys.load()?.id
        try await connect(c, key: second)
        XCTAssertEqual(c.status, .verified); XCTAssertEqual(c.replacementError, .invalidKey)
        XCTAssertEqual(try cKeys.load()?.id, id); XCTAssertTrue(c.enabled)
    }
    func testSuccessfulReplacementRequiresNewPrivacyConfirmation() async throws {
        let c = ReceiptAIConnection(keys: AIKeys(), tester: AITester { _ in }, defaults: defaults())
        try await connect(c, key: first); c.setPrivacyConfirmed(true); c.setEnabled(true)
        try await connect(c, key: second)
        XCTAssertFalse(c.privacyConfirmed); XCTAssertFalse(c.enabled); XCTAssertEqual(c.status, .verified)
    }
    func testRevokedKeyFailureRemainsFailureAfterRestart() async throws {
        let keys = AIKeys(), d = defaults()
        let first = ReceiptAIConnection(keys: keys, tester: AITester { _ in }, defaults: d)
        try await connect(first, key: self.first); first.setPrivacyConfirmed(true); first.setEnabled(true)
        let failing = ReceiptAIConnection(keys: keys, tester: AITester { _ in throw ReceiptAIError.invalidKey }, defaults: d)
        failing.verify(); try await wait { !failing.checking }
        let reopened = ReceiptAIConnection(keys: keys, tester: AITester { _ in }, defaults: d)
        XCTAssertEqual(reopened.status, .failed(.invalidKey)); XCTAssertFalse(reopened.enabled)
        XCTAssertEqual(reopened.settingsSummary, "Needs attention")
        XCTAssertNotNil(reopened.preferences.checkedAt) // Historical success is not current validity.
    }
    func testDisconnectCancelsAndRejectsLateSuccess() async throws {
        let keys = AIKeys()
        let delayed = ReceiptAIConnection(keys: keys, tester: AITester { _ in try? await Task.sleep(for: .milliseconds(150)) }, defaults: defaults())
        delayed.verify(replacement: first); delayed.disconnect()
        try await Task.sleep(for: .milliseconds(220))
        XCTAssertNil(try keys.load()); XCTAssertEqual(delayed.status, .disconnected)
    }
    func testCancelDoesNotStoreCandidateOrClearExistingKey() async throws {
        let keys = AIKeys(), d = defaults(), c = ReceiptAIConnection(keys: keys, tester: AITester { _ in }, defaults: d)
        try await connect(c, key: first)
        let slow = ReceiptAIConnection(keys: keys, tester: AITester { _ in try? await Task.sleep(for: .milliseconds(150)) }, defaults: d)
        slow.verify(replacement: second); slow.cancel()
        try await Task.sleep(for: .milliseconds(220)); XCTAssertEqual(try keys.load()?.key, first)
    }
    func testKeychainWriteAndDeletionFailureAreNotSuccessfulStates() async throws {
        let keys = AIKeys(), c = ReceiptAIConnection(keys: keys, tester: AITester { _ in }, defaults: defaults())
        keys.failSave = true; try await connect(c, key: first)
        XCTAssertEqual(c.status, .failed(.secureStorage)); XCTAssertFalse(c.hasKey)
        keys.failSave = false; try await connect(c, key: first); c.setPrivacyConfirmed(true); c.setEnabled(true)
        keys.failDelete = true; c.disconnect()
        XCTAssertEqual(c.status, .failed(.secureStorage)); XCTAssertFalse(c.enabled); XCTAssertNotNil(try keys.load())
    }
    func testCredentialIdentityMismatchDoesNotReuseRestoredConsent() async throws {
        let keys = AIKeys(), d = defaults(), c = ReceiptAIConnection(keys: keys, tester: AITester { _ in }, defaults: d)
        try await connect(c, key: first); c.setPrivacyConfirmed(true); c.setEnabled(true)
        try keys.save(.init(id: UUID(), key: second))
        let reopened = ReceiptAIConnection(keys: keys, tester: AITester { _ in }, defaults: d)
        XCTAssertEqual(reopened.status, .unverified); XCTAssertFalse(reopened.privacyConfirmed); XCTAssertFalse(reopened.enabled)
    }
    func testAllServiceFailuresAreSafeAndDisableAI() async throws {
        for error in [ReceiptAIError.offline, .timedOut, .modelUnavailable, .rateOrQuotaLimit, .billingRequired, .accessDenied, .serviceUnavailable, .invalidResponse] {
            let c = ReceiptAIConnection(keys: AIKeys(), tester: AITester { _ in throw error }, defaults: defaults())
            try await connect(c, key: first); XCTAssertEqual(c.status, .failed(error)); XCTAssertFalse(c.enabled)
            XCTAssertFalse(c.statusText.contains(first))
        }
    }
    func testTransientRetestFailureKeepsVerifiedModelEnabled() async throws {
        let keys = AIKeys(), defaults = defaults()
        let connection = ReceiptAIConnection(keys: keys, tester: AITester { _ in }, defaults: defaults)
        try await connect(connection, key: first)
        connection.setPrivacyConfirmed(true); connection.setEnabled(true)
        for error in [ReceiptAIError.offline, .timedOut, .rateOrQuotaLimit, .serviceUnavailable] {
            let failing = ReceiptAIConnection(keys: keys, tester: AITester { _ in throw error }, defaults: defaults)
            failing.verify()
            try await wait { !failing.checking }
            XCTAssertEqual(failing.status, .verified)
            XCTAssertTrue(failing.canUseAI)
            XCTAssertEqual(failing.preferences.checkedAt, connection.preferences.checkedAt)
            XCTAssertNil(failing.preferences.lastFailure)
            XCTAssertNotNil(failing.message)
        }
    }

    func testSpontaneousCancellationEndsChecking() async throws {
        let c = ReceiptAIConnection(keys: AIKeys(), tester: AITester { _ in throw CancellationError() }, defaults: defaults())
        try await connect(c, key: first)
        XCTAssertFalse(c.checking); XCTAssertFalse(c.hasKey)
    }
    func testDisableCancelsVerificationButPreservesCredential() async throws {
        let keys = AIKeys(), d = defaults()
        let c = ReceiptAIConnection(keys: keys, tester: AITester { _ in }, defaults: d)
        try await connect(c, key: first); c.setPrivacyConfirmed(true); c.setEnabled(true)
        let slow = ReceiptAIConnection(keys: keys, tester: AITester { _ in try? await Task.sleep(for: .milliseconds(150)) }, defaults: d)
        slow.verify(); XCTAssertTrue(slow.enabled); XCTAssertFalse(slow.canUseAI)
        slow.setEnabled(false)
        try await Task.sleep(for: .milliseconds(220))
        XCTAssertFalse(slow.enabled); XCTAssertNotNil(try keys.load())
    }
    func testErrorMappingNeverShowsProviderMessageOrInventsBalance() throws {
        let data = try JSONSerialization.data(withJSONObject: ["error": ["message": first, "details": [["reason": "API_KEY_INVALID"]]]])
        XCTAssertEqual(ReceiptCloudConnectionTest.error(status: 400, data: data), .invalidKey)
        for (code, expected) in [(403, ReceiptAIError.accessDenied), (404, .modelUnavailable), (429, .rateOrQuotaLimit), (402, .billingRequired), (503, .serviceUnavailable), (504, .timedOut)] {
            XCTAssertEqual(ReceiptCloudConnectionTest.error(status: code, data: Data()), expected)
        }
    }
    func testRequestUsesOnlyFixedProviderHeaderAndFictionalImage() async throws {
        let bytes = try ReceiptCloudConnectionTest.fictionalImage()
        let request = try ReceiptCloudConnectionTest.request(key: first, model: .flash, image: bytes)
        XCTAssertEqual(request.url?.host, "generativelanguage.googleapis.com"); XCTAssertNil(request.url?.query)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), first)
        XCTAssertFalse(String(decoding: request.httpBody!, as: UTF8.self).contains(first))
        let object = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        XCTAssertNil(object["tools"]); XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertLessThan(request.httpBody!.count, 300_000)
    }
    func testConnectionChecksCompletedRepliesWithoutGradingContent() throws {
        let gemini = #"{"candidates":[{"finishReason":"STOP","content":{"parts":[{"text":"OK"}]}}]}"#
        let chat = #"{"choices":[{"finish_reason":"stop","message":{"content":"OK"}}]}"#
        let claude = #"{"stop_reason":"end_turn","content":[{"type":"text","text":"OK"}]}"#
        for (model, reply) in [(ReceiptAIModel.flash, gemini), (.mini, chat), (.custom, chat), (.haiku, claude)] {
            XCTAssertNoThrow(try ReceiptCloudConnectionTest.validate(Data(reply.utf8), model: model))
            for invalid in ["{}", "not JSON", reply.replacingOccurrences(of: "OK", with: "  "),
                            reply.replacingOccurrences(of: "stop", with: "length")
                                .replacingOccurrences(of: "STOP", with: "MAX_TOKENS")] {
                XCTAssertThrowsError(try ReceiptCloudConnectionTest.validate(Data(invalid.utf8), model: model))
            }
        }
        XCTAssertThrowsError(try ReceiptAIModel.custom.candidate(Data(chat.utf8)))
    }
    func testKeychainIsDeviceOnlyNonSynchronizingAndDeletionWorks() throws {
        let account = UUID().uuidString, service = "com.sliplet.ai.unit-tests"
        let keys = ReceiptAIKeychain(service: service, account: account)
        defer { try? keys.delete() }
        try keys.save(.init(id: UUID(), key: first))
        let query: [String: Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:account,kSecReturnAttributes as String:true]
        var result: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &result), errSecSuccess)
        let attrs = try XCTUnwrap(result as? [String: Any])
        XCTAssertEqual(attrs[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        XCTAssertFalse(attrs[kSecAttrSynchronizable as String] as? Bool ?? false)
        try keys.delete(); XCTAssertNil(try keys.load())
    }
    func testUploadRechecksIdentityAndInvalidatesStaleReadiness() async throws {
        let keys = AIKeys(), connection = ReceiptAIConnection(keys: AIKeys(), tester: AITester { _ in }, defaults: defaults())
        XCTAssertThrowsError(try connection.uploadCredential())
        let c = ReceiptAIConnection(keys: keys, tester: AITester { _ in }, defaults: defaults())
        try await connect(c, key: first); c.setPrivacyConfirmed(true); c.setEnabled(true)
        try keys.save(.init(id: UUID(), key: second))
        XCTAssertThrowsError(try c.uploadCredential()); XCTAssertFalse(c.canUseAI)
        XCTAssertEqual(c.status, .unverified)
    }

}

extension ReceiptAIConnectionTests {
    func testProviderSwitchIsolatesKeysConsentAndDisconnect() async throws {
        let google = AIKeys(), openAI = AIKeys(), anthropic = AIKeys(), prefs = defaults()
        func make() -> ReceiptAIConnection {
            ReceiptAIConnection(keys: google, openAI: openAI, anthropic: anthropic,
                                tester: AITester { _ in }, defaults: prefs)
        }
        let c = make()
        try await connect(c, key: first)
        c.setPrivacyConfirmed(true)
        c.setEnabled(true)
        c.selectProvider(.openAI)
        XCTAssertFalse(c.hasKey)
        XCTAssertFalse(c.privacyConfirmed)
        XCTAssertThrowsError(try c.uploadCredential())
        c.changeModel(.flash)
        XCTAssertEqual(c.preferences.model, .mini)
        try await connect(c, key: second)
        XCTAssertFalse(c.canUseAI)
        c.setPrivacyConfirmed(true)
        c.setEnabled(true)
        let restored = make()
        XCTAssertEqual(restored.provider, .openAI)
        XCTAssertEqual(try restored.uploadCredential().key, second)
        restored.selectProvider(.anthropic)
        XCTAssertFalse(restored.hasKey)
        XCTAssertFalse(restored.canUseAI)
        restored.selectProvider(.openAI)
        restored.disconnect()
        XCTAssertEqual(restored.provider, .openAI)
        XCTAssertNil(try openAI.load())
        restored.selectProvider(.gemini)
        XCTAssertEqual(try restored.uploadCredential().key, first)
    }
}

extension ReceiptAIConnectionTests {
    func testCustomEndpointValidationAndTransport() throws {
        let name = "vendor/vision-1:free"
        for bad in ["", "http://test.invalid", "https://key@test.invalid", "https://test.invalid/a?key=x",
                    "https://test.invalid/#x", "https://test.invalid:99999", "https://test.invalid/../v1",
                    "https://test.invalid\\@other.invalid", "https://test.invalid/%2e%2e"] {
            XCTAssertNil(ReceiptCustomEndpoint(address: bad, model: name))
        }
        XCTAssertNil(ReceiptCustomEndpoint(address: "https://test.invalid", model: " "))
        XCTAssertEqual(ReceiptCustomEndpoint(address: "https://test.invalid", model: name)?.url.path, "/v1/chat/completions")
        let endpoint = try XCTUnwrap(ReceiptCustomEndpoint(address: " https://TEST.invalid:8443/api/v2/ ", model: name))
        XCTAssertEqual(endpoint.url.absoluteString, "https://test.invalid:8443/api/v2/chat/completions")
        XCTAssertEqual(ReceiptCustomEndpoint(address: endpoint.url.absoluteString, model: name), endpoint)
        XCTAssertEqual(try JSONDecoder().decode(ReceiptCustomEndpoint.self, from: JSONEncoder().encode(endpoint)), endpoint)
        let image = ReceiptUploadImage(bytes: Data("fictional".utf8), width: 1, height: 1)
        let probe = try ReceiptCloudConnectionTest.request(key: first, model: .custom, image: image.bytes, endpoint: endpoint)
        let upload = try ReceiptCloudTransport.request(upload: image, key: first, model: .custom, endpoint: endpoint)
        for request in [probe, upload] {
            XCTAssertEqual(request.url, endpoint.url)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer " + first)
            let data = try XCTUnwrap(request.httpBody)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(Set(body.keys), ["model","messages","max_tokens"])
            XCTAssertEqual(body["model"] as? String, name)
            XCTAssertNil(data.range(of: Data(first.utf8)))
            XCTAssertNotNil(data.range(of: Data(image.bytes.base64EncodedString().utf8)))
        }
        XCTAssertThrowsError(try ReceiptCloudTransport.request(upload: image, key: first, model: .custom))
        XCTAssertThrowsError(try ReceiptCloudTransport.request(upload: image, key: first, model: .mini, endpoint: endpoint))
        let envelope = Data(#"{"choices":[{"finish_reason":"stop","message":{"content":"{}"}}]}"#.utf8)
        XCTAssertEqual(try ReceiptAIModel.custom.candidate(envelope), Data("{}".utf8))
    }

    func testCustomReplacementIsAtomicAndRequiresNewConsent() async throws {
        let keys = AIKeys(), prefs = defaults()
        let tester = AITester { if $0 == "bad" { throw ReceiptAIError.invalidKey } }
        let a = try XCTUnwrap(ReceiptCustomEndpoint(address: "https://one.invalid", model: "vision-a"))
        let b = try XCTUnwrap(ReceiptCustomEndpoint(address: "https://two.invalid", model: "vision-b"))
        let c = ReceiptAIConnection(keys: AIKeys(), custom: keys, tester: tester, defaults: prefs)
        c.selectProvider(.custom)
        c.verify(replacement: first, customEndpoint: a)
        try await wait { !c.checking }
        c.setPrivacyConfirmed(true)
        c.setEnabled(true)
        let restored = ReceiptAIConnection(keys: AIKeys(), custom: keys, tester: tester, defaults: prefs)
        XCTAssertEqual(try restored.uploadCredential().endpoint, a)
        XCTAssertFalse(String(describing: prefs.dictionaryRepresentation()).contains("one.invalid"))
        restored.verify(replacement: "bad", customEndpoint: b)
        try await wait { !restored.checking }
        XCTAssertEqual(try restored.uploadCredential().key, first)
        XCTAssertEqual(restored.endpoint, a)
        restored.verify(replacement: second, customEndpoint: b)
        try await wait { !restored.checking }
        XCTAssertFalse(restored.privacyConfirmed)
        XCTAssertThrowsError(try restored.uploadCredential())
        XCTAssertThrowsError(try c.uploadCredential())
        XCTAssertEqual(restored.modelTitle, "vision-b")
        XCTAssertEqual(try keys.load()?.endpoint, b)
        restored.disconnect()
        XCTAssertNil(restored.endpoint)
        XCTAssertNil(try keys.load())
    }
}

private struct CatalogTester: ReceiptAIConnectionTesting {
    let listed: ReceiptAIModel
    func verify(key: String, model: ReceiptAIModel, endpoint: ReceiptCustomEndpoint?) async throws {}
    func models(provider: ReceiptCloudProvider, credential: ReceiptAICredential) async throws -> [ReceiptAIModel] {
        [listed]
    }
}

extension ReceiptAIConnectionTests {
    func testRetiredDefaultDoesNotOverridePhotoChoiceOrProviderOverview() async throws {
        let prefs = defaults(), google = AIKeys(), openAI = AIKeys()
        let candidate = try XCTUnwrap(ReceiptAIModel(provider: .openAI, name: "gpt-fictional"))
        let tester = CatalogTester(listed: candidate)
        let c = ReceiptAIConnection(keys: google, openAI: openAI, tester: tester, defaults: prefs)
        XCTAssertEqual(c.providerOverview, "Not connected")
        try await connect(c, key: first)
        c.setPrivacyConfirmed(true)
        c.setEnabled(true)
        c.selectProvider(.openAI)
        XCTAssertEqual(c.settingsSummary, "Not connected")
        XCTAssertEqual(c.providerOverview, "1 ready")
        try await connect(c, key: second)
        try await wait { !c.fetchingModels }
        XCTAssertTrue(c.modelOptions.contains(candidate))
        c.setPrivacyConfirmed(true)
        c.setEnabled(true)
        c.chooseForPhoto(candidate)
        XCTAssertEqual(c.activeModel, .mini)
        c.changeModel(candidate)
        XCTAssertFalse(c.canUseAI)
        c.verify()
        try await wait { !c.checking }
        c.setEnabled(true)
        prefs.set(ReceiptCloudProvider.gemini.rawValue, forKey: "ai.photoDefault")
        let restored = ReceiptAIConnection(keys: google, openAI: openAI, tester: tester, defaults: prefs)
        XCTAssertNil(prefs.object(forKey: "ai.photoDefault"))
        XCTAssertEqual(restored.providerOverview, "2 ready")
        restored.beginPhoto()
        XCTAssertEqual(restored.provider, .openAI)
        restored.chooseForPhoto(.flashLite)
        XCTAssertEqual(try restored.uploadCredential().key, first)
        restored.chooseForPhoto(.mini)
        XCTAssertEqual(restored.activeModel, .mini)
        XCTAssertEqual(try restored.uploadCredential().key, second)
        XCTAssertEqual(restored.preferences.model, candidate)
        restored.endPhoto()
        XCTAssertEqual(restored.activeModel, candidate)
        restored.beginPhoto()
        XCTAssertEqual(restored.provider, .openAI)
        restored.selectProvider(.gemini)
        restored.disconnect()
        XCTAssertEqual(restored.providerOverview, "1 ready")
        restored.beginPhoto()
        XCTAssertEqual(restored.provider, .openAI)
        restored.chooseForPhoto(candidate)
        try await connect(restored, key: first)
        restored.setPrivacyConfirmed(true)
        restored.setEnabled(true)
        XCTAssertEqual(restored.readyModels(.openAI), [candidate])
    }

    func testCatalogNamesAndRequestsStayScoped() throws {
        let google = Data(#"{"models":[{"name":"models/gemini-test","supportedGenerationMethods":["generateContent"]},{"name":"models/gemini-bad/evil","supportedGenerationMethods":["generateContent"]},{"name":"models/gemini-other","supportedGenerationMethods":["embedContent"]}]}"#.utf8)
        XCTAssertEqual(try ReceiptCloudConnectionTest.catalog(google, provider: .gemini).map(\.rawValue), ["gemini-test"])
        let list = Data(#"{"data":[{"id":"vendor/model:v1"},{"id":"vendor/model:v1"},{"id":"gpt-audio"},{"id":"gpt-test"}]}"#.utf8)
        XCTAssertEqual(try ReceiptCloudConnectionTest.catalog(list, provider: .openAI).map(\.rawValue), ["gpt-test"])
        let custom = try ReceiptCloudConnectionTest.catalog(list, provider: .custom)
        XCTAssertEqual(custom.count, 3)
        let endpoint = try XCTUnwrap(ReceiptCustomEndpoint(address: "https://test.invalid:8443/vendor/v1", model: "initial"))
        let credential = ReceiptAICredential(id: UUID(), key: first, endpoint: endpoint)
        let request = try ReceiptCloudConnectionTest.catalogRequest(provider: .custom, credential: credential)
        XCTAssertEqual(request.url?.absoluteString, "https://test.invalid:8443/vendor/v1/models")
        XCTAssertNil(request.httpBody)
        XCTAssertThrowsError(try ReceiptCloudConnectionTest.catalogRequest(provider: .openAI, credential: credential))
        let model = try XCTUnwrap(custom.last)
        let probe = try ReceiptCloudConnectionTest.request(key: first, model: model, image: Data([1]), endpoint: endpoint)
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(probe.httpBody)) as? [String: Any]
        XCTAssertEqual(body?["model"] as? String, "vendor/model:v1")
        XCTAssertEqual(try JSONDecoder().decode(ReceiptAIModel.self, from: JSONEncoder().encode(model)), model)
        XCTAssertEqual(try JSONDecoder().decode(ReceiptAIModel.self, from: Data(#""gpt-5-mini""#.utf8)), .mini)
    }
}
