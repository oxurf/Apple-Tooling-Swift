import AnalysisKit
import ArgumentParser
import Foundation

struct AnalyseCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "analyse",
        abstract: "Ask an LLM a question about selected Messages conversations.",
        discussion: "Requires OPENAI_API_KEY, except with --dry-run. By default, selected text messages from every conversation are included.")

    @OptionGroup var selection: SelectionOptions

    @Argument(help: "Legacy positional form of the question. Prefer --question.")
    var positionalQuestion: String?

    @Option(name: [.customShort("q"), .customLong("question")], help: "Question to ask about the selected conversation.")
    var questionOption: String?

    @Option(help: "LLM provider (currently: openai).")
    var provider = "openai"

    @Option(help: "Provider model name (default: gpt-5.4-mini).")
    var model = "gpt-5.4-mini"

    @Option(
        name: .customLong("subject"),
        help: ArgumentHelp(
            "Give one person's names, addresses and numbers a single pseudonym. Repeatable.",
            valueName: "Name=alias,alias"))
    var subjects: [String] = []

    @Flag(help: "Print the mapping (with real names), masked question and masked transcript. Sends nothing and needs no API key.")
    var dryRun = false

    mutating func validate() throws {
        guard questionOption != nil || positionalQuestion != nil else {
            throw ValidationError("Provide a question with --question (or as a positional argument).")
        }
        guard questionOption == nil || positionalQuestion == nil else {
            throw ValidationError("Provide the question with --question or as a positional argument, not both.")
        }
        _ = try AnalysisSubject.parse(subjects)
    }

    func run() throws {
        let question = questionOption ?? positionalQuestion ?? ""
        let (store, chats) = try selection.load()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = selection.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var entries: [ConversationEntry] = []
        for chat in chats {
            for message in try selection.messages(of: chat, in: store) {
                let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                entries.append(ConversationEntry(
                    timestamp: message.date.map(formatter.string(from:)),
                    conversation: chat.title,
                    sender: message.sender,
                    text: text))
            }
        }
        guard !entries.isEmpty else { throw ToolError.message("no text messages match the selection") }

        let context = ConversationContext(
            sourceName: "Messages",
            conversationName: selection.party ?? "all selected conversations (\(chats.count))",
            entries: entries)
        let analysis = AnalysisRun(
            question: question, subjects: try AnalysisSubject.parse(subjects),
            provider: provider, model: model, dryRun: dryRun)
        print(try analysis.output(for: context))
        if !dryRun {
            Log.info("Analysed \(entries.count) text messages across \(chats.count) conversation(s) with \(provider) / \(model).")
        }
    }
}
