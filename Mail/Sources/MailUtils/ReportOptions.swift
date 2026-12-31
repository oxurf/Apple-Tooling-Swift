import ArgumentParser
import Foundation

/// Options shared by `stats` and `topics`.
struct ReportOptions: ParsableArguments {
    @Option(
        name: .customLong("my-address"),
        help: "One of your own addresses; its emails are labelled with --me. Repeatable.")
    var myAddresses: [String] = []

    @Option(help: "Label for your own emails (default: Me). Needs --my-address.")
    var me: String?

    @Flag(help: "Use UTC instead of local time (dates, day/week/month boundaries).")
    var utc = false

    mutating func validate() throws {
        if me != nil && myAddresses.isEmpty {
            throw ValidationError("--me needs at least one --my-address.")
        }
    }

    var timeZone: TimeZone { utc ? (TimeZone(secondsFromGMT: 0) ?? .current) : .current }
    var zoneName: String { utc ? "UTC" : (TimeZone.current.abbreviation() ?? "local time") }

    /// Maps a message to the sender name shown in reports.
    func senderLabeller(names: [String: String]) -> (Message) -> String {
        let mine = Set(myAddresses.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        let people = PersonFormatter(names: names)
        let meLabel = me ?? "Me"
        return { mine.contains($0.senderEmail) ? meLabel : people.display($0.senderEmail) }
    }
}

extension LoadedMail {
    /// The emails of the selected threads, chronological. (`messages` also holds the emails of
    /// threads dropped by --party or --min-messages.)
    var selectedMessages: [Message] {
        threads.flatMap(\.messageIndexes).sorted().map { messages[$0] }
    }

    /// Header lines describing the selection.
    var selectionDescription: [String] {
        var lines: [String] = []
        if !mailboxes.isEmpty { lines.append("Mailbox:   \(mailboxes.joined(separator: ", "))") }
        if !parties.isEmpty { lines.append("Party:     \(parties.joined(separator: ", "))") }
        if let rangeDescription { lines.append("Selection: \(rangeDescription)") }
        return lines
    }
}

/// Small text-layout helpers for the reports.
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

    static func day(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// ISO 8601 calendar: weeks run Monday-Sunday.
    static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        return calendar
    }
}
