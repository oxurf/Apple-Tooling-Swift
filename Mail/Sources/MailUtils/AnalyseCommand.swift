import AnalysisKit
import ArgumentParser
import CLIKit
import Foundation

struct AnalyseCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "analyse",
        abstract: "Ask an LLM a question about the selected emails.",
        discussion: "Requires OPENAI_API_KEY, or ANTHROPIC_API_KEY with --provider anthropic, except with --dry-run. By default, every thread is included.",
        aliases: ["analyze"])

    @OptionGroup var selection: SelectionOptions
    @OptionGroup var report: ReportOptions

    @OptionGroup var ask: QuestionOptions
    @OptionGroup var llm: ProviderOptions
    @OptionGroup var pseudonyms: PseudonymOptions
    @OptionGroup var limits: InputLimitOptions

    func run() throws {
        if !pseudonyms.dryRun { try llm.checkCredentials() }
        let loaded = try selection.load()
        let messages = loaded.selectedMessages
        guard !messages.isEmpty else { throw noResults("No threads match.") }

        Log.info("Indexing .emlx files (this can take a while on large mailboxes)…")
        let locator = EmlxLocator(index: EmlxIndex(root: loaded.location.root))
        let myAddresses = Set(report.myAddresses.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        let dates = DateFormat(timeZone: selection.dates.timeZone)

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
                    timestamp: dates.seconds(message.date),
                    conversation: title,
                    sender: senderLabel(message, myAddresses: myAddresses),
                    text: text))
            }
        }
        guard !entries.isEmpty else {
            throw noResults("No emails with text match.")
        }

        let context = ConversationContext(
            sourceName: "Mail",
            conversationName: loaded.parties.isEmpty ? "all selected threads (\(loaded.threads.count))" : loaded.parties.joined(separator: ", "),
            entries: entries)
        // Without --my-address nobody is labelled as the user, and a sender could be called "Me".
        let me = report.myAddresses.isEmpty ? nil : report.me ?? "Me"
        let analysis = AnalysisRun(
            question: ask.question, subjects: try pseudonyms.resolvedSubjects(),
            provider: llm.provider, model: llm.model, dryRun: pseudonyms.dryRun, me: me,
            maxInputTokens: limits.maxInputTokens, chunking: !limits.noChunking)
        print(try analysis.output(for: context))
        if !pseudonyms.dryRun {
            Log.info("Analysed \(entries.count) email message(s) across \(loaded.threads.count) thread(s) with \(llm.provider) / \(llm.model).")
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
