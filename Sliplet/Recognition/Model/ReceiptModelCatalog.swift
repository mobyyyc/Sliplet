import Foundation

/// The provider list is a set of candidates, never proof of image support.
/// Keep the legacy string representation for previously saved models.
struct ReceiptAIModel: Codable, Identifiable, Hashable, Sendable {
    let provider: ReceiptCloudProvider
    let rawValue: String
    var id: String { provider.rawValue + ":" + rawValue }

    private init(_ provider: ReceiptCloudProvider, _ name: String) {
        self.provider = provider
        rawValue = name
    }
    static let flash = Self(.gemini, "gemini-3.6-flash")
    static let flashLite = Self(.gemini, "gemini-3.5-flash-lite")
    static let custom = Self(.custom, "openai-compatible")
    static let mini = Self(.openAI, "gpt-5-mini")
    static let haiku = Self(.anthropic, "claude-haiku-4-5-20251001")
    static let presets = [flash, flashLite, custom, mini, haiku]

    init?(provider: ReceiptCloudProvider, name: String) {
        // Gemini uses the ID as one URL path segment. Other IDs are JSON values.
        guard (1...200).contains(name.utf8.count), name.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        if provider == .gemini {
            guard name.hasPrefix("gemini-"), name.allSatisfy({ $0.isLetter || $0.isNumber || "-._".contains($0) }) else { return nil }
        }
        self.init(provider, name)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        if let legacy = Self.presets.first(where: { $0.rawValue == value }) { self = legacy; return }
        let parts = value.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let provider = ReceiptCloudProvider(rawValue: String(parts[0])),
              let model = Self(provider: provider, name: String(parts[1])) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid model")
        }
        self = model
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Self.presets.contains(self) ? rawValue : id)
    }

    var title: String {
        switch self {
        case .custom: "Custom model"
        case .mini: "GPT-5 mini"
        case .haiku: "Claude Haiku 4.5"
        case .flash: "Gemini 3.6 Flash"
        case .flashLite: "Gemini 3.5 Flash-Lite"
        default: rawValue
        }
    }
    func identifier(at endpoint: ReceiptCustomEndpoint?) -> String {
        self == .custom ? endpoint?.model ?? rawValue : rawValue
    }
}

extension ReceiptCloudConnectionTest {
    static func catalogRequest(provider: ReceiptCloudProvider, credential: ReceiptAICredential) throws -> URLRequest {
        guard (provider == .custom) == (credential.endpoint != nil) else { throw ReceiptAIError.secureStorage }
        var request: URLRequest
        switch provider {
        case .gemini:
            request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000")!)
            request.setValue(credential.key, forHTTPHeaderField: "x-goog-api-key")
        case .anthropic:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=100")!)
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            request.setValue(credential.key, forHTTPHeaderField: "x-api-key")
        case .custom, .openAI:
            let url = credential.endpoint?.url.deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("models") ?? URL(string: "https://api.openai.com/v1/models")!
            request = URLRequest(url: url)
            request.setValue("Bearer " + credential.key, forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = 12
        return request
    }

    static func catalog(_ data: Data, provider: ReceiptCloudProvider) throws -> [ReceiptAIModel] {
        guard let response = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = response[provider == .gemini ? "models" : "data"] as? [[String: Any]]
        else { throw ReceiptAIError.invalidResponse }
        var result = Set<ReceiptAIModel>()
        for entry in entries {
            let name: String
            if provider == .gemini {
                guard let path = entry["name"] as? String, path.hasPrefix("models/"),
                      (entry["supportedGenerationMethods"] as? [String])?.contains("generateContent") == true else { continue }
                name = String(path.dropFirst(7))
            } else {
                guard let id = entry["id"] as? String else { continue }
                name = id
            }
            if provider == .openAI && !name.hasPrefix("gpt-") && !name.hasPrefix("o") { continue }
            if provider != .custom && ["embedding", "tts", "transcribe", "audio", "realtime", "image", "live", "codex"].contains(where: name.contains) { continue }
            if let model = ReceiptAIModel(provider: provider, name: name) { result.insert(model) }
        }
        return result.sorted { $0.rawValue < $1.rawValue }
    }

    func models(provider: ReceiptCloudProvider, credential: ReceiptAICredential) async throws -> [ReceiptAIModel] {
        let request = try Self.catalogRequest(provider: provider, credential: credential)
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request, delegate: ReceiptAIRedirectBlocker())
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ReceiptAIError.serviceUnavailable }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1_048_576 else { throw ReceiptAIError.invalidResponse }
            data.append(byte)
        }
        return try Self.catalog(data, provider: provider)
    }
}
