import ArgumentParser

/// The options of every `analyse` command that control how much is sent in one request.
public struct InputLimitOptions: ParsableArguments {
    @Option(
        help: ArgumentHelp(
            "Most input tokens per request, instead of the model's own limit. Larger selections are split. Lower it for a model with a small context, or to have each part read more closely.",
            valueName: "tokens"))
    public var maxInputTokens: Int?

    @Flag(help: "Stop with an error if the selection does not fit in one request, instead of splitting it.")
    public var noChunking = false

    public init() {}

    public func validate() throws {
        if let maxInputTokens, maxInputTokens < ConversationAnalyzer.minimumInputTokens {
            throw ValidationError(
                "--max-input-tokens must be at least \(ConversationAnalyzer.minimumInputTokens).")
        }
    }
}
