import ArgumentParser
import CLIKit
import Foundation
import VoiceMemosKit

/// A time of day given on the command line as `HH:MM` (24-hour).
struct ClockTime: ExpressibleByArgument {
    /// Minutes since midnight, 0..<1440.
    let minutes: Int

    init(minutes: Int) {
        self.minutes = minutes
    }

    init?(argument: String) {
        let parts = argument.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
            let hour = Int(parts[0]), let minute = Int(parts[1]),
            (0..<24).contains(hour), (0..<60).contains(minute)
        else { return nil }
        minutes = hour * 60 + minute
    }

    var defaultValueDescription: String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}

struct StatsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "stats",
        abstract: "Report the time of day at which recordings were started.",
        discussion: """
            Prints the earliest, mean, P75, P95 and latest time of day at which the matching \
            recordings were started (whole minutes), and with --histogram a text histogram of those \
            times. If you record around midnight, use --day-start (for example 04:00) so that \
            late-evening and after-midnight recordings are not averaged into a meaningless midday. \
            Recordings whose audio file is not on disk count too.

            \(searchHelp)

            Examples:
              voice-memos-utils stats --search meeting
              voice-memos-utils stats --search meeting --histogram --bin-minutes 15
              voice-memos-utils stats --search idea --day-start 04:00
            """)

    @OptionGroup var selection: SelectionOptions

    @Flag(help: "Add a text histogram of the start times.")
    var histogram = false

    @Flag(name: .customLong("no-summary"), help: "Print only the histogram. Needs --histogram.")
    var noSummary = false

    @Option(
        help: ArgumentHelp(
            "Histogram bin width in minutes; must divide 1440 (e.g. 5, 15, 30, 60).",
            valueName: "minutes"))
    var binMinutes: Int = 30

    @Flag(help: "Leave empty bins out of the histogram.")
    var skipEmptyBins = false

    @Option(
        help: ArgumentHelp(
            "Time at which a day starts. Use e.g. 04:00 if you record around midnight.",
            valueName: "HH:MM"))
    var dayStart = ClockTime(minutes: 0)

    mutating func validate() throws {
        if noSummary && !histogram { throw ValidationError("--no-summary needs --histogram.") }
        // Check the lower bound first: `1440 % 0` would trap.
        if binMinutes < 1 || 1440 % binMinutes != 0 {
            throw ValidationError(
                "--bin-minutes must be a positive divisor of 1440 (e.g. 5, 10, 15, 30, 60).")
        }
    }

    func run() throws {
        let recordings = try selection.load()
        guard
            let result = StartTimeStats(
                dates: recordings.map(\.date), calendar: ReportText.calendar(selection.dates.timeZone),
                dayStartMinute: dayStart.minutes)
        else { throw noResults("No recordings match.") }

        var sections: [String] = []
        if !noSummary { sections.append(summary(result)) }
        if histogram {
            sections.append(result.histogram(binMinutes: binMinutes, skipEmptyBins: skipEmptyBins))
        }
        print(sections.joined(separator: "\n\n"))
    }

    private func summary(_ result: StartTimeStats) -> String {
        [
            "Recordings:  \(result.count)",
            "Day starts:  \(result.clock(0)) (\(selection.dates.zoneName))",
            "",
            "earliest     \(result.clock(result.earliest))",
            "mean         \(result.clock(result.mean))",
            "P75          \(result.clock(result.p75))",
            "P95          \(result.clock(result.p95))",
            "latest       \(result.clock(result.latest))",
        ].joined(separator: "\n")
    }
}
