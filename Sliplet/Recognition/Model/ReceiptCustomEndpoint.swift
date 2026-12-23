import Foundation

/// Stored together with the key. A different destination always needs a fresh key check.
struct ReceiptCustomEndpoint: Equatable, Codable, Sendable {
    let url: URL
    let model: String

    init?(address: String, model: String) {
        let input = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...1024).contains(input.utf8.count), (1...200).contains(name.utf8.count),
              name.utf8.allSatisfy({ (33...126).contains($0) }),
              input.utf8.allSatisfy({ (33...126).contains($0) }),
              !input.contains("\\"), !input.contains("%"),
              var parts = URLComponents(string: input, encodingInvalidCharacters: false),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              (1...65535).contains(parts.port ?? 443),
              !parts.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
        else { return nil }
        parts.scheme = "https"
        parts.host = host.lowercased()
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        if parts.path.isEmpty { parts.path = "/v1" }
        if !parts.path.hasSuffix("/chat/completions") { parts.path += "/chat/completions" }
        guard let url = parts.url, url.host?.lowercased() == host.lowercased(),
              url.absoluteString.utf8.count <= 1024 else { return nil }
        self.url = url
        self.model = name
    }

    private enum CodingKeys: CodingKey { case url, model }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let url = try values.decode(URL.self, forKey: .url)
        let name = try values.decode(String.self, forKey: .model)
        guard let validated = Self(address: url.absoluteString, model: name), validated.url == url,
              validated.model == name else { throw ReceiptAIError.secureStorage }
        self = validated
    }
}
