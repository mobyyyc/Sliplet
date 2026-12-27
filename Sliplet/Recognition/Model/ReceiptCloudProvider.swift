import Foundation

enum ReceiptCloudProvider: String, CaseIterable, Sendable {
    case gemini, openAI, anthropic, custom

    var name: String {
        switch self {
        case .custom: "Custom"
        case .gemini: "Google"
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic"
        }
    }
    var title: String { self == .gemini ? "Gemini" : self == .anthropic ? "Claude" : name }
    var attribution: String { self == .gemini ? "Google Gemini" : self == .anthropic ? "Anthropic Claude" : name }
    var defaultModel: ReceiptAIModel {
        switch self {
        case .custom: .custom
        case .gemini: .flashLite
        case .openAI: .mini
        case .anthropic: .haiku
        }
    }
    var keysURL: URL? {
        switch self {
        case .custom: nil
        case .gemini: URL(string: "https://aistudio.google.com/apikey")!
        case .openAI: URL(string: "https://platform.openai.com/api-keys")!
        case .anthropic: URL(string: "https://platform.claude.com/settings/keys")!
        }
    }
    var termsURL: URL? {
        switch self {
        case .custom: nil
        case .gemini: URL(string: "https://ai.google.dev/gemini-api/terms")!
        case .openAI: URL(string: "https://developers.openai.com/api/docs/guides/your-data/")!
        case .anthropic: URL(string: "https://privacy.anthropic.com/")!
        }
    }
    var usageURL: URL? {
        switch self {
        case .custom: nil
        case .gemini: URL(string: "https://aistudio.google.com/usage")!
        case .openAI: URL(string: "https://platform.openai.com/usage")!
        case .anthropic: URL(string: "https://platform.claude.com/settings/usage")!
        }
    }
    var notice: String {
        if self == .custom {
            return "The server you choose receives approved images and may retain or forward them. Check its privacy policy and fees before sending."
        }
        if self == .gemini {
            return "Uses your API allowance. People may review free-tier uploads, and Google may use them to improve its products."
        }
        return "\(name) processes approved images under your API account’s data policy. API charges may apply."
    }
}

extension ReceiptAIModel {
    // Both the synthetic check and the approved upload use the same destination.
    func visionRequest(key: String, image: Data, mime: String, prompt: String, tokens: Int,
                       endpoint: ReceiptCustomEndpoint? = nil) throws -> URLRequest {
        guard provider != .gemini else { throw ReceiptAIError.modelUnavailable }
        return try contentRequest(key: key, image: image, mime: mime, prompt: prompt, tokens: tokens, endpoint: endpoint)
    }

    func contentRequest(key: String, image: Data? = nil, mime: String = "image/jpeg", prompt: String,
                        tokens: Int, endpoint: ReceiptCustomEndpoint? = nil) throws -> URLRequest {
        guard (provider == .custom) == (endpoint != nil) else { throw ReceiptAIError.invalidResponse }
        var request: URLRequest
        let encoded = image?.base64EncodedString()
        let body: [String: Any]
        switch provider {
        case .gemini:
            guard image == nil else { throw ReceiptAIError.invalidResponse }
            request = URLRequest(url: URL(string: ReceiptCloudConnectionTest.endpoint + rawValue + ":generateContent")!)
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            body = ["contents": [["role": "user", "parts": [["text": prompt]]]],
                    "generationConfig": ["responseMimeType": "application/json", "maxOutputTokens": tokens]]
        case .openAI, .custom:
            request = URLRequest(url: endpoint?.url ?? URL(string: "https://api.openai.com/v1/chat/completions")!)
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            var parts: [[String: Any]] = [["type": "text", "text": prompt]]
            if let encoded { parts.append(["type": "image_url", "image_url": ["url": "data:\(mime);base64," + encoded]]) }

            var payload: [String: Any] = ["model": identifier(at: endpoint),
                                          "messages": [["role": "user", "content": parts]]]
            if endpoint == nil {
                payload["store"] = false
                if self == .mini { payload["reasoning_effort"] = "low" }
                payload["max_completion_tokens"] = tokens + 2048
                payload["response_format"] = ["type": "json_object"]
            } else {
                payload["max_tokens"] = tokens
            }
            body = payload
        case .anthropic:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            var parts: [[String: Any]] = [["type": "text", "text": prompt]]
            if let encoded { parts.insert(["type": "image", "source": ["type": "base64", "media_type": mime, "data": encoded]], at: 0) }

            body = ["model": rawValue, "max_tokens": tokens, "messages": [["role": "user", "content": parts]]]
        }
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    func completedText(_ data: Data) throws -> Data {
        if provider == .gemini { return try ReceiptModelAdapter.candidate(from: data) }
        guard data.count <= ReceiptModelPayload.maxBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["error"] == nil else { throw ReceiptAIError.invalidResponse }
        var text: String
        if provider == .openAI || provider == .custom {
            guard let choices = object["choices"] as? [[String: Any]], choices.count == 1,
                  choices[0]["finish_reason"] as? String == "stop",
                  let message = choices[0]["message"] as? [String: Any],
                  message["refusal"] == nil || message["refusal"] is NSNull,
                  let value = message["content"] as? String else { throw ReceiptAIError.invalidResponse }
            text = value
        } else {
            guard object["stop_reason"] as? String == "end_turn",
                  let parts = object["content"] as? [[String: Any]], parts.count == 1,
                  parts[0]["type"] as? String == "text", let value = parts[0]["text"] as? String
            else { throw ReceiptAIError.invalidResponse }
            text = value
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```json\n"), text.hasSuffix("```") { text = String(text.dropFirst(8).dropLast(3)) }
        return Data(text.utf8)
    }

    func candidate(_ data: Data) throws -> Data {
        let bytes = try completedText(data)
        if provider == .gemini { return bytes }
        guard (try? JSONSerialization.jsonObject(with: bytes)) is [String: Any] else { throw ReceiptAIError.invalidResponse }
        return bytes
    }
}
