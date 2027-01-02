import ArgumentParser
import CLIKit
import Foundation

public struct ChatTopicsCommand<Source: ChatSourceOptions>: ParsableCommand {
    public static var configuration: CommandConfiguration {
        CommandConfiguration(
            commandName: "topics",
            abstract: "List the most-discussed topics.",
            discussion: """
                Topics are the nouns found in the most messages, extracted on-device with Apple's \
                NaturalLanguage framework. One report over all the selected chats; use --party for \
                a single chat.
                """)
    }

    @OptionGroup var selection: ChatSelection<Source>
    @OptionGroup var topics: TopicOptions

    public init() {}

    public func run() throws {
        let (database, chats) = try selection.load()
        let dates = DateFormat(timeZone: selection.dates.timeZone)

        var dated: [(date: Date, item: TopicItem)] = []
        for chat in chats {
            for message in try selection.messages(of: chat, in: database) {
                guard let date = message.date else { continue }
                let text = Self.cleaned(message.text)
                if text.isEmpty { continue }
                dated.append((date, TopicItem(source: message.sender, day: dates.day(date), text: text)))
            }
        }
        guard !dated.isEmpty else { throw noResults("No text messages match.") }
        let items = dated.sorted { $0.date < $1.date }.map(\.item)

        let report = try TopicReport(.message, options: topics, maxSourceLength: 18).make(items)
        var lines = ["Chat:      \(selection.describe(chats))"]
        if selection.party != nil, let chat = chats.first { lines.append("ID:        \(chat.id)") }
        lines += [
            report.method,
            "Messages:  \(items.count) text messages analysed",
            "Range:     \(items.first?.day ?? "?") -> \(items.last?.day ?? "?") (\(selection.dates.zoneName))",
            ReportText.rule,
        ]
        print((lines + report.lines).joined(separator: "\n"))
    }

    /// Collapses newlines and drops URLs so each message is one clean paragraph.
    static func cleaned(_ raw: String) -> String {
        raw.components(separatedBy: .newlines)
            .joined(separator: " ")
            .split(separator: " ")
            .filter { !$0.hasPrefix("http") && !$0.hasPrefix("www.") }
            .joined(separator: " ")
    }
}
