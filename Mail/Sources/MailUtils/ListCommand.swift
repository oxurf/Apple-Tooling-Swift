import ArgumentParser
import CLIKit
import Foundation

struct ListCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List threads with email counts and date ranges, without writing anything.",
        discussion: """
        Accepts the same selection options as `export` (date window, --party, --min-messages, …), \
        so it shows exactly the threads `export` would write.
        """
    )

    @OptionGroup var selection: SelectionOptions

    @Option(help: "Output format.")
    var format: ListFormat = .table

    @Option(help: SortKey.help)
    var sort: SortKey = .last

    func run() throws {
        let loaded = try selection.load()
        let names = DisplayNames.collect(from: loaded.messages)
        let all = loaded.messages
        let dates = DateFormat(timeZone: selection.dates.timeZone)

        func first(_ thread: MailThread) -> Message { all[thread.messageIndexes[0]] }
        func last(_ thread: MailThread) -> Message { all[thread.messageIndexes[thread.count - 1]] }
        func title(_ thread: MailThread) -> String {
            first(thread).subject.isEmpty ? "(no subject)" : first(thread).subject
        }

        let rows = sort.sorted(
            loaded.threads, title: title, count: { $0.count },
            first: { first($0).date }, last: { last($0).date }
        ).map { thread in
            ListRow(
                id: thread.id(in: all), title: title(thread), count: thread.count,
                first: dates.iso(first(thread).date), last: dates.iso(last(thread).date),
                participants: thread.participants(in: all).map {
                    ListParticipant(address: $0.email, name: names[$0.email], sent: $0.sent)
                })
        }

        switch format {
        case .json: print(try ListOutput.json(rows))
        case .tsv:
            print(
                ListOutput.tsv(
                    header: ["count", "first", "last", "id", "title", "participants", "addresses"],
                    rows: rows.map {
                        [
                            String($0.count), $0.first, $0.last, $0.id, $0.title,
                            String($0.participants.count), $0.addresses,
                        ]
                    }))
        case .table:
            if !rows.isEmpty {
                print(
                    ListOutput.table(
                        header: ["EMAILS", "PEOPLE", "FIRST", "LAST", "SUBJECT", "PARTY EMAILS"],
                        rows: rows.map {
                            [
                                String($0.count), String($0.participants.count),
                                String($0.first.prefix(10)), String($0.last.prefix(10)),
                                String(ReportText.singleLine($0.title).prefix(80)), $0.addresses,
                            ]
                        }, rightAligned: 2))
            }
        }
        Log.info(rows.isEmpty ? "No threads match." : "\(rows.count) thread(s)")
    }
}

struct ListParticipant: Encodable {
    let address: String
    let name: String?
    /// Emails this participant sent within the thread.
    let sent: Int
}

struct ListRow: Encodable {
    /// How the thread's exported file names end.
    let id: String
    let title: String
    let count: Int
    /// ISO 8601.
    let first: String
    let last: String
    /// Most active senders first.
    let participants: [ListParticipant]

    var addresses: String { participants.map(\.address).joined(separator: ", ") }
}
