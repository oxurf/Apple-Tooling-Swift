import ArgumentParser
import AnalysisKit
import Foundation

struct AnalyseCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "analyse",
        abstract: "Ask an LLM a question about selected WhatsApp messages.",
        discussion: "Requires OPENAI_API_KEY. By default, the selected messages from every chat are included.")

    @OptionGroup var selection: SelectionOptions

    @Argument(help: "Question to ask about the selected conversation.")
    var question: String

    @Option(help: "LLM provider (currently: openai).")
    var provider = "openai"

    @Option(help: "Provider model name (default: gpt-5.4-mini).")
    var model = "gpt-5.4-mini"

    func run() throws {
        let (store, chats) = try selection.load()
        var entries: [ConversationEntry] = []
        var selectedMessageCount = 0
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = selection.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        for chat in chats {
            for message in try selection.messages(of: chat, in: store) {
                let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                entries.append(ConversationEntry(
                    timestamp: message.date.map(formatter.string(from:)),
                    conversation: chat.title,
                    sender: message.sender,
                    text: text))
                selectedMessageCount += 1
            }
        }
        guard !entries.isEmpty else { throw ToolError.message("no text messages match the selection") }

        let conversationName = selection.party ?? "all selected chats (\(chats.count))"
        let conversation = ConversationContext(
            sourceName: "WhatsApp",
            conversationName: conversationName,
            entries: entries)
        let llm = try AnalysisProviderRegistry.make(provider: provider, model: model)
        let anonymized = ConversationAnonymizer.anonymize(conversation)
        let answer = try ConversationAnalyzer(provider: llm).answer(question: question, about: anonymized.context)
        print(anonymized.restore(answer))
        Log.info("Analysed \(selectedMessageCount) text messages across \(chats.count) chat(s) with \(provider) / \(model).")
    }
}
