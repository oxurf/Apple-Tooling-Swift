import ArgumentParser
import Foundation

struct ChatMessage {
    let date: Date?
    let sender: String
    /// Text for `topics`; empty when there is nothing to analyse.
    let text: String
    var attachments = ""
    /// `false` for system events, which `list` and `stats` ignore.
    var counted = true
}

/// A `--from` / `--to` value: YYYY-MM-DD, "YYYY-MM-DD HH:MM[:SS]" or ISO 8601.
struct DateInput: ExpressibleByArgument {
    let text: String

    init?(argument: String) {
        text = argument.trimmingCharacters(in: .whitespaces)
        if parse(in: .current) == nil { return nil }
    }

    func parse(in timeZone: TimeZone) -> (date: Date, dateOnly: Bool)? {
        if let date = ISO8601DateFormatter().date(from: text) { return (date, false) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.isLenient = false
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss",
                       "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return (date, format == "yyyy-MM-dd") }
        }
        return nil
    }
}

struct DateWindow {
    var lower: Date?
    var upper: Date?
    /// `true` when `upper` is the start of the day after a bare --to date.
    var upperExclusive = false

    init(from: DateInput? = nil, to: DateInput? = nil, timeZone: TimeZone = .current) {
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

    /// Undated messages only belong to an unbounded window.
    func contains(_ date: Date?) -> Bool {
        if lower == nil && upper == nil { return true }
        guard let date else { return false }
        if let lower, date < lower { return false }
        if let upper, upperExclusive ? date >= upper : date > upper { return false }
        return true
    }
}

/// Options shared by every subcommand.
struct SelectionOptions: ParsableArguments {
    @OptionGroup var source: StoreOptions

    @Option(help: "Only one chat, by name, phone number or chat ID. An exact match wins, otherwise a unique partial match.")
    var party: String?

    @Option(help: "Only messages on or after this date (YYYY-MM-DD or a date-time).")
    var from: DateInput?

    @Option(help: "Only messages on or before this date. A bare YYYY-MM-DD includes the whole day.")
    var to: DateInput?

    @Option(help: "Label for your own messages.")
    var me = "Me"

    @Flag(help: "Use UTC instead of local time (dates, timestamps, day/week/month boundaries).")
    var utc = false

    var timeZone: TimeZone { utc ? (TimeZone(secondsFromGMT: 0) ?? .current) : .current }
    var zoneName: String { utc ? "UTC" : (TimeZone.current.abbreviation() ?? "local time") }
    var window: DateWindow { DateWindow(from: from, to: to, timeZone: timeZone) }

    mutating func validate() throws {
        if let lower = from?.parse(in: timeZone)?.date, let upper = to?.parse(in: timeZone)?.date,
            lower > upper
        {
            throw ValidationError("--from must not be later than --to.")
        }
    }

    /// Opens a private copy of the database and applies --party.
    func load() throws -> (store: ChatStore, chats: [Chat]) {
        let store = try source.open()
        var chats = try store.chats()
        if let party { chats = [try store.select(chats, party: party)] }
        return (store, chats)
    }

    /// The chat's messages inside the --from / --to window, chronological.
    func messages(of chat: Chat, in store: ChatStore) throws -> [ChatMessage] {
        let window = self.window
        return try store.messages(of: chat, me: me).filter { window.contains($0.date) }
    }
}

/// Date and table helpers for the reports.
enum ReportText {
    static func padLeft(_ value: String, _ width: Int) -> String {
        String(repeating: " ", count: max(0, width - value.count)) + value
    }

    static func padRight(_ value: String, _ width: Int) -> String {
        value + String(repeating: " ", count: max(0, width - value.count))
    }

    static func clip(_ value: String, _ limit: Int) -> String {
        value.count <= limit ? value : String(value.prefix(limit - 1)) + "…"
    }

    static func byCountThenName(_ a: (key: String, value: Int), _ b: (key: String, value: Int)) -> Bool {
        a.value != b.value ? a.value > b.value : a.key < b.key
    }

    static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        return calendar
    }

    static func day(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
