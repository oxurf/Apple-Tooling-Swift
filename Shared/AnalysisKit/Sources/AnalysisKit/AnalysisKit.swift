import Foundation

/// Provider-neutral input so other message sources can reuse the same LLM interface.
public struct ConversationEntry {
    public let timestamp: String?
    public let conversation: String
    public let sender: String
    public let text: String

    public init(timestamp: String?, conversation: String, sender: String, text: String) {
        self.timestamp = timestamp
        self.conversation = conversation
        self.sender = sender
        self.text = text
    }

    /// The entry as sent to a provider.
    var line: String {
        "\(timestamp.map { "[\($0)] " } ?? "")\(conversation) / \(sender): \(text)"
    }
}

public struct ConversationContext {
    /// What a request is for. Only a conversation too large for one request has the other stages.
    public enum Stage {
        /// Answer from the transcript.
        case answer
        /// Take notes on one part of the transcript.
        case extract
        /// Shorten those notes.
        case condense
        /// Answer from the notes.
        case answerFromEvidence
    }

    public let sourceName: String
    public let conversationName: String
    public private(set) var entries: [ConversationEntry]
    /// What the user tells the model about the participants. Unlike the transcript, not "data".
    public private(set) var notes: [String]
    public private(set) var stage = Stage.answer

    public init(
        sourceName: String, conversationName: String, entries: [ConversationEntry], notes: [String] = []
    ) {
        self.sourceName = sourceName
        self.conversationName = conversationName
        self.entries = entries
        self.notes = notes
    }

    /// The same conversation, notes included, with other entries.
    func with(entries: [ConversationEntry]) -> ConversationContext {
        var copy = self
        copy.entries = entries
        return copy
    }

    func with(entries: [ConversationEntry], stage: Stage) -> ConversationContext {
        var copy = with(entries: entries)
        copy.stage = stage
        return copy
    }

    func with(notes: [String]) -> ConversationContext {
        var copy = self
        copy.notes = notes
        return copy
    }

    static let notesTitle = "Notes from the user (first person means the user)"

    /// The notes as sent to a provider, or nil if there are none.
    var notesBlock: String? {
        notes.isEmpty ? nil : "\(Self.notesTitle):\n\(noteLines.joined(separator: "\n"))"
    }

    var noteLines: [String] { notes.map { "- \($0)" } }

    /// The transcript text sent to a provider, one line per entry.
    var transcript: String {
        entries.map(\.line).joined(separator: "\n")
    }
}

public protocol ConversationAnalysisProvider {
    /// The most input tokens the model accepts in one request, or nil if that is not known.
    var maxInputTokens: Int? { get }

    /// A local estimate of the tokens in a text, which should not be too low.
    func estimatedTokens(in text: String) -> Int

    /// Throws if the API key is missing. Sends nothing.
    func checkCredentials() throws

    /// - Parameter question: the user's question, or what to do with the text in the stages
    ///   `.extract` and `.condense`.
    func answer(question: String, about conversation: ConversationContext) throws -> String
}

extension ConversationAnalysisProvider {
    public var maxInputTokens: Int? { nil }
    public func estimatedTokens(in text: String) -> Int { TokenEstimate.tokens(in: text) }
    public func checkCredentials() throws {}
}

public enum AnalysisKitError: Error, LocalizedError {
    case message(String)

    public var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

/// Registry is the only provider-specific selection point used by the CLI.
public enum AnalysisProviderRegistry {
    public static func make(provider: String, model: String) throws -> ConversationAnalysisProvider {
        switch provider.lowercased() {
        case "openai": return OpenAIAnalysisProvider(model: model)
        case "anthropic": return AnthropicAnalysisProvider(model: model)
        default:
            throw AnalysisKitError.message(
                "unsupported provider '\(provider)'; currently available: openai, anthropic")
        }
    }

    public static func defaultModel(provider: String) -> String? {
        switch provider.lowercased() {
        case "openai": return "gpt-5.4-mini"
        case "anthropic": return "claude-opus-5-6"
        default: return nil
        }
    }
}

public struct OpenAIAnalysisProvider: ConversationAnalysisProvider {
    static let keyVariable = "OPENAI_API_KEY"

    public let model: String
    private let session: URLSession

    public var maxInputTokens: Int? { OpenAIModelLimits.maxInputTokens(for: model) }

    public func checkCredentials() throws { _ = try ProviderHTTP.key(Self.keyVariable) }

    public init(model: String) {
        self.model = model
        self.session = .shared
    }

    init(model: String, session: URLSession) {
        self.model = model
        self.session = session
    }

    public func answer(question: String, about conversation: ConversationContext) throws -> String {
        var request = ProviderHTTP.request("https://api.openai.com/v1/chat/completions")
        request.setValue("Bearer \(try ProviderHTTP.key(Self.keyVariable))", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(
            ChatCompletionsRequest(
                model: model,
                messages: [ChatCompletionMessage(role: "user", content: conversation.prompt(question: question))]))

        let (status, data) = try ProviderHTTP.send(request, in: session, to: "OpenAI")
        guard (200..<300).contains(status) else {
            let error = try? JSONDecoder().decode(OpenAIErrorEnvelope.self, from: data).error
            let detail = error?.message ?? String(data: data, encoding: .utf8) ?? "unknown error"
            // Over the model's limit, or over the account's tokens per minute.
            let isTooLarge = error?.code == "context_length_exceeded" || error?.type == "tokens"
            let hint = isTooLarge ? ProviderHTTP.smallerRequestsHint : ""
            throw AnalysisKitError.message("OpenAI API error (HTTP \(status)): \(detail)\(hint)")
        }
        do {
            let decoded = try JSONDecoder().decode(ChatCompletionsResponse.self, from: data)
            guard let answer = decoded.choices.first?.message.content, !answer.isEmpty else {
                throw AnalysisKitError.message("OpenAI returned no answer text.")
            }
            return answer
        } catch let error as AnalysisKitError { throw error }
        catch { throw AnalysisKitError.message("could not read OpenAI response: \(error.localizedDescription)") }
    }
}

private struct ChatCompletionsRequest: Encodable {
    let model: String
    let messages: [ChatCompletionMessage]
}

private struct ChatCompletionMessage: Codable {
    let role: String
    let content: String
}

private struct ChatCompletionsResponse: Decodable {
    struct Choice: Decodable { let message: ChatCompletionMessage }
    let choices: [Choice]
}

private struct OpenAIErrorEnvelope: Decodable {
    struct APIError: Decodable {
        let message: String
        let type: String?
        let code: String?
    }
    let error: APIError
}
