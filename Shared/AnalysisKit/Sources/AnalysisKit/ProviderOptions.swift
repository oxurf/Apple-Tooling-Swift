import ArgumentParser

/// The options of every `analyse` command that choose the LLM.
public struct ProviderOptions: ParsableArguments {
    @Option(help: ArgumentHelp("LLM provider: openai or anthropic.", valueName: "name"))
    public var provider = "openai"

    @Option(
        name: .customLong("model"),
        help: ArgumentHelp(
            "Provider model name (default: gpt-5.4-mini for openai, claude-opus-5-6 for anthropic).",
            valueName: "model"))
    var requestedModel: String?

    public init() {}

    public var model: String {
        requestedModel ?? AnalysisProviderRegistry.defaultModel(provider: provider) ?? ""
    }

    public func validate() throws {
        _ = try AnalysisProviderRegistry.make(provider: provider, model: model)
        // Otherwise the text would be sent to a company that the user did not mean.
        for (prefix, owner) in [("claude", "anthropic"), ("gpt", "openai")]
        where model.lowercased().hasPrefix(prefix) && provider.lowercased() != owner {
            throw ValidationError("'\(model)' is not a model of \(provider). Use --provider \(owner).")
        }
    }

    /// Call before loading anything, unless nothing will be sent: loading can take a long time.
    public func checkCredentials() throws {
        try AnalysisProviderRegistry.make(provider: provider, model: model).checkCredentials()
    }
}
