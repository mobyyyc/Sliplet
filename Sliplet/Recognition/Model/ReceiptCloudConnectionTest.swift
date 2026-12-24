import Foundation
import UIKit

/// No redirects: never forward a personal key to a different endpoint.
final class ReceiptAIRedirectBlocker: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
struct ReceiptCloudConnectionTest: ReceiptAIConnectionTesting {
    var makeSession: @Sendable () -> URLSession = Self.ephemeralSession
    static let maximumResponseBytes = 65_536
    static let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/"
    @MainActor static func fictionalImage() throws -> Data {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
            UIColor.black.setFill()
            context.fill(CGRect(x: 32, y: 32, width: 64, height: 64))
        }
        guard let bytes = image.pngData() else { throw ReceiptAIError.invalidResponse }; return bytes
    }
    static func request(key: String, model: ReceiptAIModel, image: Data, endpoint custom: ReceiptCustomEndpoint? = nil) throws -> URLRequest {
        let prompt = "Connection test. Reply only with a short JSON object, for example {\"ok\":true}."
        if model.provider != .gemini {
            var request = try model.visionRequest(key: key, image: image, mime: "image/png", prompt: prompt, tokens: 512, endpoint: custom)
            request.timeoutInterval = 60
            guard let size = request.httpBody?.count, size <= 300_000 else { throw ReceiptAIError.invalidResponse }
            return request
        }
        var body: [String: Any] = ["contents": [["role": "user", "parts": [["inlineData": ["mimeType": "image/png", "data": image.base64EncodedString()]], ["text": prompt]]]],
                                  "generationConfig": ["maxOutputTokens": 512, "thinkingConfig": ["thinkingLevel": "low"], "responseMimeType": "application/json"]]
        if model != .flash && model != .flashLite, var config = body["generationConfig"] as? [String: Any] {
            config.removeValue(forKey: "thinkingConfig")
            body["generationConfig"] = config
        }
        var request = URLRequest(url: URL(string: endpoint + model.rawValue + ":generateContent")!)
        request.httpMethod = "POST"; request.timeoutInterval = 60
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        guard request.httpBody!.count <= 300_000 else { throw ReceiptAIError.invalidResponse }
        return request
    }
    /// Categorize only structured status/reason codes. Never display provider text.
    static func error(status: Int, data: Data) -> ReceiptAIError {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let error = object?["error"] as? [String: Any]
        let reasons = (error?["details"] as? [[String: Any]] ?? []).compactMap { $0["reason"] as? String }
        if status == 401 || reasons.contains("API_KEY_INVALID") || reasons.contains("API_KEY_EXPIRED") { return .invalidKey }
        switch status {
        case 402: return .billingRequired
        case 403: return .accessDenied
        case 404: return .modelUnavailable
        case 429: return .rateOrQuotaLimit
        case 408, 504: return .timedOut
        default: return .serviceUnavailable
        }
    }
    static func validate(_ data: Data, model: ReceiptAIModel = .flashLite) throws {
        // This probe tests the image request path, not transcription accuracy.
        guard data.count <= maximumResponseBytes,
              let response = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              response["error"] == nil,
              let bytes = try? model.completedText(data),
              !String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw ReceiptAIError.invalidResponse }
    }
    static func ephemeralSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil; configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil; configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 60; configuration.timeoutIntervalForResource = 90
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }
    func verify(key: String, model: ReceiptAIModel, endpoint: ReceiptCustomEndpoint? = nil) async throws {
        let image = try await Self.fictionalImage()
        let request = try Self.request(key: key, model: model, image: image, endpoint: endpoint)
        try Task.checkCancellation()
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        do {
            let (stream, response) = try await session.bytes(for: request, delegate: ReceiptAIRedirectBlocker())
            guard let response = response as? HTTPURLResponse else { throw ReceiptAIError.invalidResponse }
            var data = Data()
            for try await byte in stream {
                try Task.checkCancellation()
                guard data.count < Self.maximumResponseBytes else { throw ReceiptAIError.invalidResponse }
                data.append(byte)
            }
            guard response.statusCode == 200 else { throw Self.error(status: response.statusCode, data: data) }
            try Self.validate(data, model: model)
        } catch is CancellationError { throw CancellationError() }
        catch let error as ReceiptAIError { throw error }
        catch let error as URLError {
            if Task.isCancelled || error.code == .cancelled { throw CancellationError() }
            switch error.code {
            case .timedOut: throw ReceiptAIError.timedOut
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: throw ReceiptAIError.offline
            default: throw ReceiptAIError.serviceUnavailable
            }
        } catch { throw ReceiptAIError.serviceUnavailable }
    }
}
