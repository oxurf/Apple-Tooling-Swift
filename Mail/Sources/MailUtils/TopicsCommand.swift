import ArgumentParser
import CLIKit
import Foundation

struct TopicsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "topics",
        abstract: "List the most-discussed topics.",
        discussion: """
            Topics are the nouns found in the most emails, extracted on-device with Apple's \
            NaturalLanguage framework. Only the newly written text of each email is analysed \
            (quoted history and signatures are stripped), plus each thread's subject once. \
            With no --party, all selected threads are included. Reads the .emlx files.
            """
    )

    @OptionGroup var selection: SelectionOptions
    @OptionGroup var report: ReportOptions

    @OptionGroup var topics: TopicOptions

    func run() throws {
        let loaded = try selection.load()
        let messages = loaded.selectedMessages
        if messages.isEmpty { throw noResults("No threads match.") }

        Log.info("Indexing .emlx files (this can take a while on large mailboxes)…")
        let locator = EmlxLocator(index: EmlxIndex(root: loaded.location.root))
        let label = report.senderLabeller(names: DisplayNames.collect(from: loaded.messages))
        let dates = DateFormat(timeZone: selection.dates.timeZone)

        var prepared: [TopicItem] = []
        var seenThreads = Set<Int64>()
        var missingBodies = 0

        for message in messages {
            var parts: [String] = []
            let threadKey = message.conversationID > 0 ? message.conversationID : -message.primaryRowID
            let isFirstOfThread = seenThreads.insert(threadKey).inserted

            let parsed = locator.locate(message).flatMap {
                try? EmlxReader.parse(url: $0, stripHTMLQuotes: true)
            }
            if isFirstOfThread {
                let subject = TextTools.oneLine(message.subject).replacingOccurrences(
                    of: #"^(\s*(re|fwd?|aw|sv|wg)\s*:\s*)+"#, with: "",
                    options: [.regularExpression, .caseInsensitive])
                if !subject.isEmpty { parts.append(subject + ".") }
            }
            if let parsed {
                parts.append(QuoteStripper.newText(parsed.body))
            } else {
                missingBodies += 1
            }

            // One clean paragraph, without links and addresses.
            let text = parts.joined(separator: "\n")
                .split(whereSeparator: \.isWhitespace)
                .filter { !$0.contains("://") && !$0.contains("www.") && !$0.contains("@") }
                .joined(separator: " ")
            if text.isEmpty { continue }
            prepared.append(TopicItem(source: label(message), day: dates.day(message.date), text: text))
        }

        guard !prepared.isEmpty else { throw noResults("No emails with text match.") }

        let ranked = try TopicReport(.email, options: topics, maxSourceLength: 40).make(prepared)
        var lines = loaded.selectionDescription
        lines.append(ranked.method)
        lines.append("Emails:    \(prepared.count) analysed, \(missingBodies) without a body file")
        lines.append(
            "Range:     \(prepared.first?.day ?? "?") -> \(prepared.last?.day ?? "?") (\(selection.dates.zoneName))")
        lines.append(ReportText.rule)
        lines += ranked.lines
        print(lines.joined(separator: "\n"))
    }
}
