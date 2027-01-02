import XCTest

@testable import AnalysisKit

private final class StubProtocol: URLProtocol {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = ""
    nonisolated(unsafe) static var request: URLRequest?
    nonisolated(unsafe) static var requestBody = Data()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.request = request
        Self.requestBody = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4_096)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
                Self.requestBody.append(contentsOf: buffer[..<count])
            }
            stream.close()
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private func stream(_ events: String..., stop: String = #"{"stop_reason":"end_turn"}"#) -> String {
    let all = [#"{"type":"message_start","message":{"id":"m","usage":{"input_tokens":1}}}"#] + events + [
        #"{"type":"message_delta","delta":\#(stop),"usage":{"output_tokens":2}}"#, #"{"type":"message_stop"}"#,
    ]
    return all.map { "event: x\ndata: \($0)\n\n" }.joined()
}

private func text(_ text: String) -> String {
    #"{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"\#(text)"}}"#
}

final class AnthropicProviderTests: XCTestCase {
    private let chat = ConversationContext(
        sourceName: "Test", conversationName: "Test",
        entries: [ConversationEntry(timestamp: nil, conversation: "G", sender: "Bob", text: "Ciao, perché?")])
    private var previousKey: String?

    override func setUp() {
        previousKey = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]
        setenv("ANTHROPIC_API_KEY", "test-key", 1)
        StubProtocol.status = 200
        StubProtocol.body = stream(text("ok"))
    }

    override func tearDown() {
        if let previousKey { setenv("ANTHROPIC_API_KEY", previousKey, 1) } else { unsetenv("ANTHROPIC_API_KEY") }
    }

    private func answer(model: String = "claude-opus-5-6") throws -> String {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return try AnthropicAnalysisProvider(model: model, session: URLSession(configuration: configuration))
            .answer(question: "Q?", about: chat)
    }

    private func assertFails(with parts: String..., file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try answer(), file: file, line: line) { error in
            for part in parts {
                XCTAssertTrue(error.localizedDescription.contains(part), error.localizedDescription, file: file, line: line)
            }
        }
    }

    func testRequest() throws {
        // (model, thinking is sent, fallback is sent)
        for (model, thinking, fallback) in [
            ("claude-opus-5-6", true, true), ("claude-sonnet-5-6", true, true), ("claude-haiku-5-5", true, false),
            ("claude-haiku-4-5-20251001", false, false), ("claude-unknown-9", false, false),
        ] {
            XCTAssertEqual(try answer(model: model), "ok")
            let request = try XCTUnwrap(StubProtocol.request)
            XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "test-key")
            XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
            XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta") != nil, fallback, model)

            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: StubProtocol.requestBody) as? [String: Any])
            XCTAssertEqual(body["model"] as? String, model)
            XCTAssertEqual(body["max_tokens"] as? Int, 64_000)
            XCTAssertEqual(body["stream"] as? Bool, true)
            XCTAssertEqual(body["thinking"] as? [String: String], thinking ? ["type": "adaptive"] : nil, model)
            XCTAssertEqual(body["fallbacks"] as? String, fallback ? "default" : nil, model)
            XCTAssertEqual(
                body["messages"] as? [[String: String]], [["role": "user", "content": chat.prompt(question: "Q?")]])
        }
    }

    func testJoinsTextAndSkipsThinkingAndUnknownEvents() throws {
        StubProtocol.body = stream(
            #"{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"secret"}}"#,
            #"{"type":"ping"}"#, #"{"type":"something_new","delta":{"kind":1}}"#,
            #"{"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}"#,
            text("Perché "), text("sì\\n"), text("a\u{2028}b"))
        XCTAssertEqual(try answer(), "Perché sì\na\u{2028}b")
        StubProtocol.body = StubProtocol.body.replacingOccurrences(of: "\n", with: "\r\n")
        XCTAssertEqual(try answer(), "Perché sì\na\u{2028}b")
    }

    func testIncompleteAnswersAreErrors() {
        StubProtocol.body = stream(
            text("Part"), stop: #"{"stop_reason":"refusal","stop_details":{"type":"refusal","category":"bio","explanation":null}}"#)
        assertFails(with: "declined to answer: bio")
        StubProtocol.body = stream(stop: #"{"stop_reason":"refusal","stop_details":null}"#)
        assertFails(with: "declined to answer.")
        StubProtocol.body = stream(text("Part"), stop: #"{"stop_reason":"max_tokens"}"#)
        assertFails(with: "cut off")
        StubProtocol.body = "data: \(text("Part"))\n\n"
        assertFails(with: "interrupted")
        StubProtocol.body = "data: \(text("Part"))\n\n" + #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#
        assertFails(with: "Overloaded")
        StubProtocol.body = stream()
        assertFails(with: "no answer text")
    }

    func testHTTPErrors() {
        StubProtocol.body = #"{"type":"error","error":{"type":"x","message":"Nope."}}"#
        for (status, hasHint) in [(400, false), (401, false), (413, true), (429, true), (529, false)] {
            StubProtocol.status = status
            XCTAssertThrowsError(try answer()) {
                XCTAssertTrue($0.localizedDescription.contains("Anthropic API error (HTTP \(status)): Nope."))
                XCTAssertEqual($0.localizedDescription.contains("--max-input-tokens"), hasHint, "\(status)")
            }
        }
    }

    func testMissingKey() {
        unsetenv("ANTHROPIC_API_KEY")
        StubProtocol.request = nil
        assertFails(with: "ANTHROPIC_API_KEY is not set.")
        XCTAssertThrowsError(try AnthropicAnalysisProvider(model: "m").checkCredentials())
        XCTAssertNil(StubProtocol.request)
    }

    func testLimitsLeaveRoomForTheAnswer() {
        XCTAssertEqual(AnthropicAnalysisProvider(model: "claude-opus-5-6").maxInputTokens, 936_000)
        XCTAssertEqual(AnthropicAnalysisProvider(model: "claude-haiku-4-5-20251001").maxInputTokens, 136_000)
        XCTAssertNil(AnthropicAnalysisProvider(model: "claude-unknown-9").maxInputTokens)
    }

    func testEstimatesMoreTokensThanForOpenAI() throws {
        let words = String(repeating: "word ", count: 1_000)
        XCTAssertEqual(OpenAIAnalysisProvider(model: "m").estimatedTokens(in: words), 1_000)
        XCTAssertEqual(AnthropicAnalysisProvider(model: "m").estimatedTokens(in: words), 1_500)
        // The estimate of the provider decides whether a conversation is split.
        let long = ConversationContext(
            sourceName: "Test", conversationName: "Test",
            entries: (1...3).map { ConversationEntry(timestamp: nil, conversation: "\($0)", sender: "Bob", text: words) })
        func parts(_ provider: any ConversationAnalysisProvider) throws -> Int {
            try ConversationAnalyzer(provider: provider, maxInputTokens: 4_500).plan(question: "Q?", about: long).parts.count
        }
        XCTAssertEqual(try parts(OpenAIAnalysisProvider(model: "m")), 1)
        XCTAssertGreaterThan(try parts(AnthropicAnalysisProvider(model: "m")), 1)
    }
}

final class ProviderOptionsTests: XCTestCase {
    func testDefaults() throws {
        for (arguments, provider, model) in [
            ([], "openai", "gpt-5.4-mini"),
            (["--provider", "anthropic"], "anthropic", "claude-opus-5-6"),
            (["--provider", "Anthropic", "--model", "claude-haiku-5-5"], "Anthropic", "claude-haiku-5-5"),
            (["--model", "o3"], "openai", "o3"),
        ] {
            let options = try ProviderOptions.parse(arguments)
            XCTAssertEqual(options.provider, provider)
            XCTAssertEqual(options.model, model)
        }
    }

    func testRejectsUnknownProvidersAndModelsOfAnotherProvider() {
        for arguments in [
            ["--provider", "other"], ["--model", "claude-opus-5-6"], ["--provider", "anthropic", "--model", "gpt-5.4-mini"],
        ] {
            XCTAssertThrowsError(try ProviderOptions.parse(arguments), "\(arguments)")
        }
    }
}
