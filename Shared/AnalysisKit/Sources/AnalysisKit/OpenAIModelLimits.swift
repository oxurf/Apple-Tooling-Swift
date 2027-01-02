import Foundation

/// The most input tokens each OpenAI model accepts in one request.
///
/// From https://developers.openai.com/api/docs/models (January 2027): the published maximum input,
/// or the context window minus the maximum output where no maximum input is given. Lists only
/// models that support Chat Completions, which is the API the adapter calls.
enum OpenAIModelLimits {
    private static let maxInputTokens: [String: Int] = {
        let models: [(limit: Int, names: [String])] = [
            (
                922_000,
                [
                    "gpt-5.4", "gpt-5.5", "gpt-5.6-luna", "gpt-5.6-sol", "gpt-5.6-terra", "gpt-6-astra",
                    "gpt-6-luna", "gpt-6-sol", "gpt-6.1-sol", "gpt-6.1-terra", "gpt-6.2-astra", "gpt-6.2-sol",
                    "gpt-6.3-astra",
                ]
            ),
            (
                272_000,
                [
                    "gpt-5", "gpt-5-mini", "gpt-5-nano", "gpt-5.1", "gpt-5.2", "gpt-5.4-mini", "gpt-5.4-nano",
                    "chat-latest",
                ]
            ),
            (1_014_808, ["gpt-4.1", "gpt-4.1-mini", "gpt-4.1-nano"]),
            (111_616, ["gpt-4o", "gpt-4o-mini"]),
            (100_000, ["o3", "o4-mini"]),
        ]
        return Dictionary(uniqueKeysWithValues: models.flatMap { group in group.names.map { ($0, group.limit) } })
    }()

    /// Also accepts a dated snapshot, such as `gpt-5.4-mini-2026-03-17`. Any other suffix may be
    /// another model with another limit, so it is unknown.
    static func maxInputTokens(for model: String) -> Int? {
        let name = model.lowercased()
        let base = name.replacingOccurrences(of: #"-\d{4}-\d{2}-\d{2}$"#, with: "", options: .regularExpression)
        return maxInputTokens[base]
    }
}
