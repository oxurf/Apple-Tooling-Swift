import AnalysisKit
import ArgumentParser
import CLIKit
import Foundation

public struct ChatAnalyseCommand<Source: ChatSourceOptions>: ParsableCommand {
    public static var configuration: CommandConfiguration {
        CommandConfiguration(
            commandName: "analyse",
            abstract: "Ask an LLM a question about the selected messages.",
            discussion: """
                Requires OPENAI_API_KEY, or ANTHROPIC_API_KEY with --provider anthropic, except with \
                --dry-run. By default, the text messages of every chat are included.
                """,
            aliases: ["analyze"])
    }

    @OptionGroup var selection: ChatSelection<Source>
    @OptionGroup var ask: QuestionOptions
    @OptionGroup var llm: ProviderOptions
    @OptionGroup var pseudonyms: PseudonymOptions
    @OptionGroup var limits: InputLimitOptions

    public init() {}

    public func run() throws {
        if !pseudonyms.dryRun { try llm.checkCredentials() }
        let (database, chats) = try selection.load()
        let dates = DateFormat(timeZone: selection.dates.timeZone)

        var entries: [ConversationEntry] = []
        for chat in chats {
            for message in try selection.messages(of: chat, in: database) {
                let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                entries.append(
                    ConversationEntry(
                        timestamp: message.date.map(dates.seconds), conversation: chat.title,
                        sender: message.sender, text: text))
            }
        }
        guard !entries.isEmpty else { throw noResults("No text messages match.") }

        let analysis = AnalysisRun(
            question: ask.question, subjects: try pseudonyms.resolvedSubjects(),
            provider: llm.provider, model: llm.model, dryRun: pseudonyms.dryRun, me: selection.me,
            maxInputTokens: limits.maxInputTokens, chunking: !limits.noChunking)
        print(
            try analysis.output(
                for: ConversationContext(
                    sourceName: Source.appName,
                    conversationName: selection.party ?? selection.describe(chats), entries: entries)))
        if !pseudonyms.dryRun {
            Log.info(
                "Analysed \(entries.count) text message(s) in \(chats.count) chat(s) with \(llm.provider) / \(llm.model).")
        }
    }
}
