import ArgumentParser
import Foundation

/// A `--date`, `--from` or `--to` value: YYYY-MM-DD, "YYYY-MM-DD HH:MM[:SS]" or ISO 8601.
public struct DateInput: ExpressibleByArgument {
    public let text: String

    public init?(argument: String) {
        text = argument.trimmingCharacters(in: .whitespaces)
        if parse(in: .current) == nil { return nil }
    }

    /// `dateOnly` is true for a bare YYYY-MM-DD, which then means midnight in `timeZone`.
    public func parse(in timeZone: TimeZone) -> (date: Date, dateOnly: Bool)? {
        let iso = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [
            [.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds],
        ] {
            iso.formatOptions = options
            if let date = iso.date(from: text) { return (date, false) }
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.isLenient = false
        for format in [
            "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm", "yyyy-MM-dd",
        ] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return (date, format == "yyyy-MM-dd") }
        }
        return nil
    }
}

public struct DateWindow {
    public private(set) var lower: Date?
    public private(set) var upper: Date?
    /// `true` when `upper` is the start of the day after a bare --to date.
    public private(set) var upperExclusive = false

    public init(from: DateInput? = nil, to: DateInput? = nil, timeZone: TimeZone = .current) {
        lower = from?.parse(in: timeZone)?.date
        if let end = to?.parse(in: timeZone) {
            if end.dateOnly {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = timeZone
                upper = calendar.date(byAdding: .day, value: 1, to: end.date)
                upperExclusive = true
            } else {
                upper = end.date
            }
        }
    }

    public var isBounded: Bool { lower != nil || upper != nil }

    /// Undated items only belong to an unbounded window.
    public func contains(_ date: Date?) -> Bool {
        guard isBounded else { return true }
        guard let date else { return false }
        if let lower, date < lower { return false }
        if let upper, upperExclusive ? date >= upper : date > upper { return false }
        return true
    }

    var isReversed: Bool {
        guard let lower, let upper else { return false }
        return upperExclusive ? lower >= upper : lower > upper
    }
}

/// The date options of every command that selects by date.
public struct DateOptions: ParsableArguments {
    @Option(
        help: ArgumentHelp("Only this day. Same as --from and --to with that day.", valueName: "day"))
    public var date: DateInput?

    @Option(
        help: ArgumentHelp(
            "Only items on or after this date: YYYY-MM-DD, \"YYYY-MM-DD HH:MM\" or ISO 8601.",
            valueName: "date"))
    public var from: DateInput?

    @Option(
        help: ArgumentHelp(
            "Only items on or before this date. A bare YYYY-MM-DD includes the whole day.",
            valueName: "date"))
    public var to: DateInput?

    @Flag(help: "Use UTC instead of local time, for the options above and for the output.")
    public var utc = false

    public init() {}

    public var timeZone: TimeZone { utc ? (TimeZone(secondsFromGMT: 0) ?? .current) : .current }
    public var zoneName: String { utc ? "UTC" : (TimeZone.current.abbreviation() ?? "local time") }
    public var window: DateWindow {
        DateWindow(from: date ?? from, to: date ?? to, timeZone: timeZone)
    }

    /// "from X to Y" as typed, or nil without date options.
    public var rangeDescription: String? {
        if let date { return "on \(date.text)" }
        let parts = [from.map { "from \($0.text)" }, to.map { "to \($0.text)" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    public func validate() throws {
        if let date {
            guard from == nil, to == nil else {
                throw ValidationError("--date cannot be combined with --from or --to.")
            }
            guard date.parse(in: timeZone)?.dateOnly == true else {
                throw ValidationError("--date takes a day, such as 2026-01-31.")
            }
        }
        if window.isReversed { throw ValidationError("--from must not be later than --to.") }
    }
}
