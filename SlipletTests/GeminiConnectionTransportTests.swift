import XCTest
@testable import Sliplet

/// Intercepts only this test session. No live endpoints or real keys are contacted.
private final class FictionalGeminiProtocol: URLProtocol, @unchecked Sendable {
    final class State: @unchecked Sendable {
        let lock = NSLock()
        var status = 200
        var bytes = Data()
        var error: URLError?
        var calls = 0
    }
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let values = Self.state.lock.withLock { () -> (Int, Data, URLError?) in
            Self.state.calls += 1; return (Self.state.status, Self.state.bytes, Self.state.error)
        }
        if let error = values.2 { client?.urlProtocol(self, didFailWithError: error); return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: values.0, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: values.1); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { }
}
@MainActor final class GeminiConnectionTransportTests: XCTestCase {
    func run(status: Int = 200, bytes: Data = Data(), error: URLError? = nil) async throws {
        FictionalGeminiProtocol.state.lock.withLock {
            FictionalGeminiProtocol.state.status = status; FictionalGeminiProtocol.state.bytes = bytes
            FictionalGeminiProtocol.state.error = error; FictionalGeminiProtocol.state.calls = 0
        }
        let tester = ReceiptCloudConnectionTest(makeSession: {
            let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [FictionalGeminiProtocol.self]
            return URLSession(configuration: config)
        })
        try await tester.verify(key: "FICTIONAL_TRANSPORT_KEY", model: .flash)
    }
    func testTransportMapsStatusWithoutRetry() async throws {
        for (status, expected) in [(401, ReceiptAIError.invalidKey), (403, .accessDenied), (404, .modelUnavailable), (429, .rateOrQuotaLimit), (503, .serviceUnavailable)] {
            do { try await run(status: status); XCTFail("Expected failure") }
            catch { XCTAssertEqual(error as? ReceiptAIError, expected) }
            XCTAssertEqual(FictionalGeminiProtocol.state.lock.withLock { FictionalGeminiProtocol.state.calls }, 1)
        }
    }
    func testTransportRejectsOversizedResponse() async throws {
        do { try await run(bytes: Data(repeating: 65, count: 65_537)); XCTFail("Expected bound") }
        catch { XCTAssertEqual(error as? ReceiptAIError, .invalidResponse) }
    }
    func testTransportMapsOfflineAndTimeout() async throws {
        for (code, expected) in [(URLError.Code.notConnectedToInternet, ReceiptAIError.offline), (.timedOut, .timedOut)] {
            do { try await run(error: URLError(code)); XCTFail("Expected failure") }
            catch { XCTAssertEqual(error as? ReceiptAIError, expected) }
        }
    }
    func testTransportAcceptsOnlyValidImageReading() async throws {
        let text = "{\"merchant\":\"SLIPLET TEST\",\"total\":\"1.00\",\"items\":[{\"description\":\"TEST APPLES\",\"amount\":\"1.00\"}]}"
        let bytes = try JSONSerialization.data(withJSONObject: ["candidates": [["finishReason":"STOP","content":["parts":[["text":text]]]]]])
        try await run(bytes: bytes)
    }
    func testRedirectDelegateRejectsDestination() async throws {
        let request = URLRequest(url: URL(string: "https://example.invalid")!)
        let session = URLSession(configuration: .ephemeral); defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: request) // Not resumed.
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<URLRequest?, Never>) in
            ReceiptAIRedirectBlocker().urlSession(session, task: task,
                willPerformHTTPRedirection: HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: nil, headerFields: nil)!,
                newRequest: request) { continuation.resume(returning: $0) }
        }
        XCTAssertNil(result)
    }
}

extension GeminiConnectionTransportTests {
    func testOtherProvidersUseOnlyTheirOwnAuthAndReviewedImage() async throws {
        let image = ReceiptUploadImage(bytes: Data("fictional".utf8), width: 1, height: 1)
        let key = "fake-secret-key-for-testing"
        let json = #"{"merchant":"SLIPLET TEST","total":"1.00","items":[{"description":"TEST APPLES","amount":"1.00"}]}"#
        for model in [ReceiptAIModel.mini, .haiku] {
            let openAI = model == .mini
            let request = try ReceiptCloudTransport.request(upload: image, key: key, model: model)
            let probe = try ReceiptCloudConnectionTest.request(key: key, model: model, image: image.bytes)
            XCTAssertEqual(probe.url, request.url)
            for r in [probe, request] {
                XCTAssertEqual(r.url?.host, openAI ? "api.openai.com" : "api.anthropic.com")
                XCTAssertNil(r.value(forHTTPHeaderField: "x-goog-api-key"))
                XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), openAI ? "Bearer " + key : nil)
                XCTAssertEqual(r.value(forHTTPHeaderField: "x-api-key"), openAI ? nil : key)
                let body = try XCTUnwrap(r.httpBody)
                XCTAssertNil(body.range(of: Data(key.utf8)))
                XCTAssertNotNil(body.range(of: Data(image.bytes.base64EncodedString().utf8)))
            }
            let obj: [String: Any] = openAI
                ? ["choices": [["finish_reason": "stop", "message": ["content": json]]]]
                : ["stop_reason": "end_turn", "content": [["type": "text", "text": json]]]
            let bytes = try JSONSerialization.data(withJSONObject: obj)
            try ReceiptCloudConnectionTest.validate(bytes, model: model)
            XCTAssertThrowsError(try (openAI ? ReceiptAIModel.haiku : .mini).candidate(bytes))
            let truncated = String(decoding: bytes, as: UTF8.self)
                .replacingOccurrences(of: openAI ? "\"stop\"" : "\"end_turn\"", with: "\"length\"")
            XCTAssertThrowsError(try model.candidate(Data(truncated.utf8)))
            FictionalGeminiProtocol.state.lock.withLock {
                FictionalGeminiProtocol.state.status = 200
                FictionalGeminiProtocol.state.bytes = bytes
                FictionalGeminiProtocol.state.error = nil
                FictionalGeminiProtocol.state.calls = 0
            }
            let transport = ReceiptCloudTransport(makeSession: {
                let config = URLSessionConfiguration.ephemeral
                config.protocolClasses = [FictionalGeminiProtocol.self]
                return URLSession(configuration: config)
            })
            let result = try await transport.read(upload: image, key: key, model: model)
            XCTAssertEqual(result, Data(json.utf8))
            XCTAssertEqual(FictionalGeminiProtocol.state.lock.withLock { FictionalGeminiProtocol.state.calls }, 1)
        }
    }
}
