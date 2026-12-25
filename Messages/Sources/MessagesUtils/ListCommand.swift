import ArgumentParser
import Foundation

enum ListFormat: String, ExpressibleByArgument, CaseIterable {
    case table, tsv, json
}

enum SortKey: String, ExpressibleByArgument, CaseIterable {
    case first, last, count, name
}

struct ListRow: Encodable {
    let name: String
    let id: String
    let type: String
    let messages: Int
    /// ISO 8601; empty when no message has a date.
    let first: String
    let last: String
}

struct ListCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List chats with message counts and date ranges, without writing anything.")

    @OptionGroup var selection: SelectionOptions

    @Option(help: "Output format: table, tsv or json.")
    var format: ListFormat = .table

    @Option(help: "Sort by first (oldest first message), last (most recent), count or name.")
    var sort: SortKey = .last

    func run() throws {
        let (store, chats) = try selection.load()
        let iso = ISO8601DateFormatter()
        iso.timeZone = selection.timeZone

        var rows: [ListRow] = []
        for chat in chats {
            let messages = try selection.messages(of: chat, in: store).filter(\.counted)
            if messages.isEmpty { continue }
            let dates = messages.compactMap(\.date)
            rows.append(
                ListRow(
                    name: chat.title, id: chat.id, type: chat.type, messages: messages.count,
                    first: dates.min().map { iso.string(from: $0) } ?? "",
                    last: dates.max().map { iso.string(from: $0) } ?? ""))
        }

        switch sort {
        case .first: rows.sort { $0.first < $1.first }
        case .last: rows.sort { $0.last > $1.last }
        case .count: rows.sort { $0.messages > $1.messages }
        case .name: rows.sort { $0.name.lowercased() < $1.name.lowercased() }
        }

        switch format {
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            print(String(decoding: try encoder.encode(rows), as: UTF8.self))
        case .tsv:
            for row in rows {
                let fields = [String(row.messages), row.first, row.last, row.type, row.id, row.name]
                print(fields.map(Self.singleLine).joined(separator: "\t"))
            }
        case .table:
            print("MESSAGES  FIRST       LAST        CHAT")
            for row in rows {
                print(
                    ReportText.padLeft(String(row.messages), 8) + "  "
                        + ReportText.padRight(String(row.first.prefix(10)), 10) + "  "
                        + ReportText.padRight(String(row.last.prefix(10)), 10) + "  "
                        + Self.singleLine(row.name))
            }
        }
    }

    private static func singleLine(_ text: String) -> String {
        text.components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: "\t")))
            .joined(separator: " ")
    }
}
