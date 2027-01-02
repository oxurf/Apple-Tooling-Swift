import ArgumentParser
import CLIKit
import Foundation

struct StatsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "stats",
        abstract: "Count emails per sender per day, ISO week and month.",
        discussion: """
            Accepts the same selection options as `export` and `list`, and prints one combined \
            report over all the selected threads. With --party, whole threads are counted, \
            including emails between other people; add --only to count only the emails that \
            feature the address.
            """
    )

    @OptionGroup var selection: SelectionOptions
    @OptionGroup var report: ReportOptions

    func run() throws {
        let loaded = try selection.load()
        let messages = loaded.selectedMessages
        if messages.isEmpty { throw noResults("No threads match.") }

        let label = report.senderLabeller(names: DisplayNames.collect(from: loaded.messages))
        let dates = DateFormat(timeZone: selection.dates.timeZone)
        // A timestamp of 0 or less means "no date".
        let stats = SenderStats(
            messages.map { (date: $0.timestamp > 0 ? $0.date : nil, sender: label($0)) },
            timeZone: selection.dates.timeZone)

        var lines = loaded.selectionDescription
        lines.append(
            "Emails:    \(stats.counted) from \(stats.totals.count) sender(s) in \(loaded.threads.count) thread(s)")
        if let first = stats.first, let last = stats.last {
            lines.append(
                "Range:     \(dates.day(first)) -> \(dates.day(last)) (\(selection.dates.zoneName))")
        }
        if stats.undated > 0 {
            lines.append("Note:      \(stats.undated) email(s) without a valid date were skipped")
        }
        lines.append(ReportText.rule)
        print((lines + stats.sections(.email)).joined(separator: "\n"))
    }
}
