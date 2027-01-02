import ArgumentParser
import CLIKit
import Foundation

public struct ChatStatsCommand<Source: ChatSourceOptions>: ParsableCommand {
    public static var configuration: CommandConfiguration {
        CommandConfiguration(
            commandName: "stats",
            abstract: "Count messages per sender per day, ISO week and month.",
            discussion: "One report per chat; every chat unless --party is given.")
    }

    @OptionGroup var selection: ChatSelection<Source>

    public init() {}

    public func run() throws {
        let (database, chats) = try selection.load()
        let dates = DateFormat(timeZone: selection.dates.timeZone)
        var printed = 0

        for chat in chats {
            let messages = try selection.messages(of: chat, in: database).filter(\.counted)
            if messages.isEmpty { continue }
            let stats = SenderStats(
                messages.map { (date: $0.date, sender: $0.sender) }, timeZone: selection.dates.timeZone)

            var lines = [
                "Chat:      \(chat.title)",
                "ID:        \(chat.id)",
                "Type:      \(chat.type)",
                "Messages:  \(stats.counted) from \(stats.totals.count) sender(s)",
            ]
            if let first = stats.first, let last = stats.last {
                lines.append(
                    "Range:     \(dates.day(first)) -> \(dates.day(last)) (\(selection.dates.zoneName))")
            }
            if stats.undated > 0 {
                lines.append("Note:      \(stats.undated) message(s) without a valid date were skipped")
            }
            lines.append(ReportText.rule)

            if printed > 0 { print("\n") }
            print((lines + stats.sections(.message)).joined(separator: "\n"))
            printed += 1
        }
        if printed == 0 { throw noResults("No messages match.") }
    }
}
