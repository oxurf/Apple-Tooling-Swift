import AnalysisKit
import ArgumentParser
import Foundation

struct AnalyseCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "analyse",
        abstract: "Ask an LLM a question about selected Mail threads.",
        discussion: "Requires OPENAI_API_KEY, except with --dry-run. Uses the same thread and email filters as the other commands.")

    @OptionGroup var selection: SelectionOptions
    @OptionGroup var report: ReportOptions

    @Argument(help: "Legacy positional form of the question. Prefer --question.")
    var positionalQuestion: String?

    @Option(name: [.customShort("q"), .customLong("question")], help: "Question to ask about the selected Mail conversations.")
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
        let loaded = try selection.load()
        let messages = loaded.selectedMessages
        guard !messages.isEmpty else { throw ExportError.io("No emails match the selection.") }

        Log.info("Indexing .emlx files (this can take a while on large mailboxes)…")
        let locator = EmlxLocator(index: EmlxIndex(root: loaded.location.root))
        let myAddresses = Set(report.myAddresses.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = report.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var entries: [ConversationEntry] = []
        var missingBodies = 0
        for thread in loaded.threads {
            let threadMessages = thread.messageIndexes.map { loaded.messages[$0] }
            guard let first = threadMessages.first else { continue }
            let firstParsed = locator.locate(first).flatMap {
                try? EmlxReader.parse(url: $0)
            }
            let title = TextTools.subject(of: first, parsed: firstParsed)
            for message in threadMessages {
                let parsed = message.primaryRowID == first.primaryRowID
                    ? firstParsed
                    : locator.locate(message).flatMap { try? EmlxReader.parse(url: $0) }
                let body = parsed?.body ?? message.snippet ?? ""
                let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
                if parsed == nil { missingBodies += 1 }
                guard !text.isEmpty else { continue }
                entries.append(ConversationEntry(
                    timestamp: formatter.string(from: message.date),
                    conversation: title,
                    sender: senderLabel(message, myAddresses: myAddresses),
                    text: text))
            }
        }
        guard !entries.isEmpty else {
            throw ExportError.io("No email bodies or snippets with text match the selection.")
        }

        let context = ConversationContext(
            sourceName: "Mail",
            conversationName: loaded.parties.isEmpty ? "all selected threads (\(loaded.threads.count))" : loaded.parties.joined(separator: ", "),
            entries: entries)
        let analysis = AnalysisRun(
            question: question, subjects: try AnalysisSubject.parse(subjects),
            provider: provider, model: model, dryRun: dryRun)
        print(try analysis.output(for: context))
        if !dryRun {
            Log.info("Analysed \(entries.count) email message(s) across \(loaded.threads.count) thread(s) with \(provider) / \(model).")
        }
        if missingBodies > 0 {
            Log.info("Used snippets where bodies were unavailable for \(missingBodies) email(s).")
        }
    }

    private func senderLabel(_ message: Message, myAddresses: Set<String>) -> String {
        if myAddresses.contains(message.senderEmail) { return report.me ?? "Me" }
        let name = message.senderName.trimmingCharacters(in: CharacterSet(charactersIn: "\"' \t"))
        return name.isEmpty || name.lowercased() == message.senderEmail ? message.senderEmail : name
    }
}
