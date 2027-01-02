import Foundation

/// Calls Claude through the Anthropic Messages API.
public struct AnthropicAnalysisProvider: ConversationAnalysisProvider {
    static let keyVariable = "ANTHROPIC_API_KEY"
    /// Includes the model's thinking. Also kept free in the context window.
    private static let maxOutputTokens = 64_000

    public let model: String
    private let session: URLSession

    public init(model: String) { self.init(model: model, session: .shared) }

    init(model: String, session: URLSession) {
        self.model = model
        self.session = session
    }

    public var maxInputTokens: Int? {
        Model.known(model).map { $0.contextTokens - Self.maxOutputTokens }
    }

    /// Claude takes more tokens than `TokenEstimate` is calibrated for: at least 15-20% for English,
    /// and more for other languages.
    public func estimatedTokens(in text: String) -> Int {
        (TokenEstimate.tokens(in: text) * 3 + 1) / 2
    }

    public func checkCredentials() throws { _ = try ProviderHTTP.key(Self.keyVariable) }

    public func answer(question: String, about conversation: ConversationContext) throws -> String {
        let known = Model.known(model)
        var request = ProviderHTTP.request("https://api.anthropic.com/v1/messages")
        request.setValue(try ProviderHTTP.key(Self.keyVariable), forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if known?.hasFallback == true {
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try JSONEncoder().encode(
            MessagesRequest(
                model: model, maxTokens: Self.maxOutputTokens, stream: true,
                messages: [.init(role: "user", content: conversation.prompt(question: question))],
                thinking: known?.hasAdaptiveThinking == true ? .init(type: "adaptive") : nil,
                fallbacks: known?.hasFallback == true ? "default" : nil))

        let (status, data) = try ProviderHTTP.send(request, in: session, to: "Anthropic")
        guard (200..<300).contains(status) else {
            let detail = (try? JSONDecoder().decode(ErrorEnvelope.self, from: data).error.message)
                ?? String(data: data, encoding: .utf8) ?? "unknown error"
            // Too large a request, or over the account's tokens per minute.
            let hint = status == 413 || status == 429 ? ProviderHTTP.smallerRequestsHint : ""
            throw AnalysisKitError.message("Anthropic API error (HTTP \(status)): \(detail)\(hint)")
        }
        return try Self.answer(fromStream: data)
    }

    /// The text of a complete event stream. Streaming is used only so that the connection stays
    /// active while a long answer is written.
    static func answer(fromStream data: Data) throws -> String {
        var text = ""
        var stop: Event.Delta?
        var isComplete = false
        // By byte: the text in an event can contain Unicode line separators.
        let prefix = Data("data:".utf8)
        for line in data.split(separator: UInt8(ascii: "\n")) where line.starts(with: prefix) {
            let event: Event
            do { event = try JSONDecoder().decode(Event.self, from: Data(line.dropFirst(prefix.count))) }
            catch { throw AnalysisKitError.message("could not read Anthropic response: \(error.localizedDescription)") }
            switch event.type {
            case "content_block_start": text += event.contentBlock?.text ?? ""
            case "content_block_delta": text += event.delta?.text ?? ""
            case "message_delta": if event.delta?.stopReason != nil { stop = event.delta }
            case "message_stop": isComplete = true
            case "error": throw AnalysisKitError.message("Anthropic API error: \(event.error?.message ?? "unknown error")")
            default: break
            }
        }

        guard isComplete else { throw AnalysisKitError.message("the answer from Anthropic was interrupted. Try again.") }
        switch stop?.stopReason {
        case "refusal":
            let reason = stop?.stopDetails.flatMap { $0.explanation ?? $0.category }.map { ": \($0)" } ?? "."
            throw AnalysisKitError.message("Claude declined to answer\(reason) Rephrase the question, or use another model.")
        case "max_tokens", "model_context_window_exceeded":
            throw AnalysisKitError.message(
                "Claude's answer was cut off because it became too long. Ask for a shorter answer, or narrow the selection.")
        default: break
        }
        guard !text.isEmpty else { throw AnalysisKitError.message("Anthropic returned no answer text.") }
        return text
    }

    // MARK: - Models

    struct Model {
        let contextTokens: Int
        /// Whether thinking is set with `adaptive`. Haiku 4.5 rejects that.
        let hasAdaptiveThinking: Bool
        /// Whether the API can pass a request that the model's safety filter declined to another
        /// Claude model. Other models can reject the parameter.
        let hasFallback: Bool

        /// From the Claude model documentation (January 2027).
        private static let all: [String: Model] = {
            let current = Model(contextTokens: 1_000_000, hasAdaptiveThinking: true, hasFallback: true)
            let withoutFallback = Model(contextTokens: 1_000_000, hasAdaptiveThinking: true, hasFallback: false)
            return [
                "claude-fable-5-2": current, "claude-fable-5-1": current, "claude-fable-5": current,
                "claude-opus-5-6": current, "claude-opus-5-5": current, "claude-opus-5": current,
                "claude-sonnet-5-6": current, "claude-sonnet-5-5": current,
                "claude-sonnet-5": withoutFallback, "claude-haiku-5-5": withoutFallback,
                "claude-opus-4-8": withoutFallback, "claude-opus-4-7": withoutFallback,
                "claude-opus-4-6": withoutFallback, "claude-sonnet-4-6": withoutFallback,
                "claude-haiku-4-5": Model(contextTokens: 200_000, hasAdaptiveThinking: false, hasFallback: false),
            ]
        }()

        /// Also accepts a dated snapshot, such as `claude-haiku-4-5-20251001`.
        static func known(_ name: String) -> Model? {
            all[name.replacingOccurrences(of: #"-\d{8}$"#, with: "", options: .regularExpression)]
        }
    }
}

private struct MessagesRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }
    struct Thinking: Encodable { let type: String }

    let model: String
    let maxTokens: Int
    let stream: Bool
    let messages: [Message]
    let thinking: Thinking?
    let fallbacks: String?

    enum CodingKeys: String, CodingKey {
        case model, stream, messages, thinking, fallbacks
        case maxTokens = "max_tokens"
    }
}

private struct Event: Decodable {
    struct Block: Decodable { let text: String? }
    struct StopDetails: Decodable {
        let category: String?
        let explanation: String?
    }
    struct Delta: Decodable {
        let text: String?
        let stopReason: String?
        let stopDetails: StopDetails?

        enum CodingKeys: String, CodingKey {
            case text
            case stopReason = "stop_reason"
            case stopDetails = "stop_details"
        }
    }

    let type: String
    let contentBlock: Block?
    let delta: Delta?
    let error: ErrorEnvelope.APIError?

    enum CodingKeys: String, CodingKey {
        case type, delta, error
        case contentBlock = "content_block"
    }
}

private struct ErrorEnvelope: Decodable {
    struct APIError: Decodable { let message: String }
    let error: APIError
}
