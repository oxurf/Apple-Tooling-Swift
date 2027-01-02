import ArgumentParser
import CLIKit
import Foundation

struct ListRow: Encodable {
    let id: String
    let title: String
    let type: String
    let count: Int
    /// ISO 8601; empty when no message has a date.
    let first: String
    let last: String
}

public struct ChatListCommand<Source: ChatSourceOptions>: ParsableCommand {
    public static var configuration: CommandConfiguration {
        CommandConfiguration(
            commandName: "list",
            abstract: "List chats with message counts and date ranges, without writing anything.")
    }

    @OptionGroup var selection: ChatSelection<Source>

    @Option(help: "Output format.")
    var format: ListFormat = .table

    @Option(help: SortKey.help)
    var sort: SortKey = .last

    public init() {}

    public func run() throws {
        let (database, chats) = try selection.load()
        let dates = DateFormat(timeZone: selection.dates.timeZone)

        var found: [(chat: Source.Database.Chat, count: Int, first: Date?, last: Date?)] = []
        for chat in chats {
            let messages = try selection.messages(of: chat, in: database).filter(\.counted)
            if messages.isEmpty { continue }
            let times = messages.compactMap(\.date)
            found.append((chat, messages.count, times.min(), times.max()))
        }
        let rows = sort.sorted(
            found, title: { $0.chat.title }, count: { $0.count }, first: { $0.first }, last: { $0.last }
        ).map {
            ListRow(
                id: $0.chat.id, title: $0.chat.title, type: $0.chat.type, count: $0.count,
                first: $0.first.map(dates.iso) ?? "", last: $0.last.map(dates.iso) ?? "")
        }

        switch format {
        case .json: print(try ListOutput.json(rows))
        case .tsv:
            print(
                ListOutput.tsv(
                    header: ["count", "first", "last", "id", "title", "type"],
                    rows: rows.map { [String($0.count), $0.first, $0.last, $0.id, $0.title, $0.type] }))
        case .table:
            if !rows.isEmpty {
                print(
                    ListOutput.table(
                        header: ["MESSAGES", "FIRST", "LAST", "CHAT"],
                        rows: rows.map {
                            [String($0.count), String($0.first.prefix(10)), String($0.last.prefix(10)), $0.title]
                        }))
            }
        }
        Log.info(rows.isEmpty ? "No chats match." : "\(rows.count) chat(s)")
    }
}
