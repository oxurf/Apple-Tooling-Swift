import ArgumentParser
import CLIKit
import Foundation
import VoiceMemosKit

enum RecordingFormat: String, ExpressibleByArgument, CaseIterable {
    /// One path per line, for scripts.
    case paths
    case table, tsv, json
}

struct ListRow: Encodable {
    let title: String
    /// ISO 8601.
    let date: String
    let path: String
    /// Whether the audio file is on disk.
    let available: Bool
}

struct ListCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List recordings, as paths or with their titles and dates.",
        discussion: """
            Prints the path of each matching audio file, one per line, oldest first, which is ideal \
            for scripting. With --describe, each match is printed as a "Description:" line (the \
            recording's title, as shown and editable in Voice Memos) followed by a "Path:" line, \
            with a blank line between recordings.

            \(searchHelp)

            Examples:
              voice-memos-utils list --date 2026-10-23
              voice-memos-utils list --from 2026-10-01 --to 2026-10-31 --format table
              voice-memos-utils list --search '"team meeting" and (budget or roadmap)'
            """)

    @OptionGroup var selection: SelectionOptions

    @Option(help: "Output format.")
    var format: RecordingFormat = .paths

    @Flag(
        name: [.customLong("describe"), .customShort("d")],
        help: "Print each match as \"Description: <title>\" followed by \"Path: <path>\".")
    var describe = false

    @Flag(help: "Also list recordings whose audio file isn't on disk (e.g. evicted to iCloud).")
    var includeMissing = false

    mutating func validate() throws {
        if describe && format != .paths {
            throw ValidationError("--describe cannot be combined with --format.")
        }
    }

    func run() throws {
        let found = try selection.load()
        let recordings = includeMissing ? found : found.filter(\.audioFileExists)
        let dates = DateFormat(timeZone: selection.dates.timeZone)
        let rows = recordings.map {
            ListRow(
                title: $0.displayName, date: dates.iso($0.date), path: $0.audioURL.path,
                available: $0.audioFileExists)
        }

        switch format {
        case .json: print(try ListOutput.json(rows))
        case .tsv:
            print(
                ListOutput.tsv(
                    header: ["date", "title", "path", "available"],
                    rows: rows.map { [$0.date, $0.title, $0.path, String($0.available)] }))
        case .table:
            if !rows.isEmpty {
                print(
                    ListOutput.table(
                        header: ["DATE", "TITLE", "PATH"],
                        rows: recordings.map {
                            [String(dates.seconds($0.date).prefix(16)), $0.displayName, $0.audioURL.path]
                        }, rightAligned: 0))
            }
        case .paths:
            for (index, row) in rows.enumerated() {
                if describe {
                    if index > 0 { print("") }
                    print("Description: \(ReportText.singleLine(row.title))")
                    print("Path: \(row.path)")
                } else {
                    print(row.path)
                }
            }
        }

        if found.isEmpty { Log.info("No recordings match.") }
        let skipped = found.count - recordings.count
        if skipped > 0 {
            Log.info(
                "Skipped \(skipped) matching recording(s) whose audio file isn't on disk (possibly evicted to iCloud). "
                    + "Use --include-missing to list them anyway.")
        }
    }
}
