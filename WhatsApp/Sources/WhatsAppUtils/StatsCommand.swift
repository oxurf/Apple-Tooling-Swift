import ArgumentParser
import Foundation

struct ChatStats {
    typealias Buckets = [String: [String: Int]]  // period label -> sender -> emails

    var daily: Buckets = [:]
    var weekly: Buckets = [:]
    var monthly: Buckets = [:]
    var totals: [String: Int] = [:]
    var counted = 0
    var undated = 0
    var first: Date?
    var last: Date?

    /// `items` must be chronological.
    static func compute(_ items: [ChatMessage], timeZone: TimeZone) -> ChatStats {
        let calendar = ReportText.calendar(timeZone)
        var stats = ChatStats()
        for item in items {
            guard let date = item.date else {
                stats.undated += 1
                continue
            }
            let day = ReportText.day(date, calendar: calendar)
            let week = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
            let weekStart = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
            let weekLabel = String(format: "%04d-W%02d", week.yearForWeekOfYear ?? 0, week.weekOfYear ?? 0)
                + " (\(ReportText.day(weekStart, calendar: calendar)))"

            stats.daily[day, default: [:]][item.sender, default: 0] += 1
            stats.weekly[weekLabel, default: [:]][item.sender, default: 0] += 1
            stats.monthly[String(day.prefix(7)), default: [:]][item.sender, default: 0] += 1
            stats.totals[item.sender, default: 0] += 1
            stats.counted += 1
            if stats.first == nil { stats.first = date }
            stats.last = date
        }
        return stats
    }

    /// With more senders than this, periods are printed as lists instead of a table.
    private static let tableSenderLimit = 6

    var senders: [String] { totals.sorted(by: ReportText.byCountThenName).map(\.key) }

    func sections() -> [String] {
        guard counted > 0 else { return ["No dated messages to count."] }
        var lines = ["", "Total per sender", "----------------"]
        let width = senders.map { min($0.count, 50) }.max() ?? 0
        for sender in senders {
            let count = totals[sender] ?? 0
            let share = String(format: "%.1f%%", Double(count) * 100 / Double(counted))
            lines.append(
                "\(ReportText.padRight(ReportText.clip(sender, 50), width))  "
                    + "\(ReportText.padLeft(String(count), 7))  \(ReportText.padLeft(share, 6))")
        }
        lines += section("Messages per day", "Date", daily)
        lines += section("Messages per week (ISO, Mon-Sun)", "Week", weekly)
        lines += section("Messages per month", "Month", monthly)
        return lines
    }

    private func section(_ title: String, _ periodHeader: String, _ data: Buckets) -> [String] {
        var lines = ["", title, String(repeating: "-", count: title.count)]
        let periods = data.keys.sorted()
        let senders = self.senders

        guard senders.count <= Self.tableSenderLimit else {
            let width = senders.map { min($0.count, 50) }.max() ?? 0
            for period in periods {
                let counts = data[period] ?? [:]
                lines.append("\(period)  (total \(counts.values.reduce(0, +)))")
                for (sender, count) in counts.sorted(by: ReportText.byCountThenName) {
                    let name = ReportText.padRight(ReportText.clip(sender, 50), width)
                    lines.append("    \(name)  \(ReportText.padLeft(String(count), 5))")
                }
            }
            return lines
        }

        var table: [[String]] = [[periodHeader] + senders.map { ReportText.clip($0, 24) } + ["Total"]]
        for period in periods {
            let counts = data[period] ?? [:]
            let cells = senders.map { counts[$0].map(String.init) ?? "-" }
            table.append([period] + cells + [String(counts.values.reduce(0, +))])
        }
        let widths = table[0].indices.map { column in table.map { $0[column].count }.max() ?? 0 }
        for row in table {
            let cells = row.enumerated().map { column, cell in
                column == 0
                    ? ReportText.padRight(cell, widths[column])
                    : ReportText.padLeft(cell, widths[column])
            }
            lines.append(cells.joined(separator: "  "))
        }
        return lines
    }
}

struct StatsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "stats",
        abstract: "Count messages per sender per day, ISO week and month.",
        discussion: "One report per chat; every chat unless --party is given.")

    @OptionGroup var selection: SelectionOptions

    func run() throws {
        let (store, chats) = try selection.load()
        let calendar = ReportText.calendar(selection.timeZone)
        var printed = 0

        for chat in chats {
            let messages = try selection.messages(of: chat, in: store).filter(\.counted)
            if messages.isEmpty { continue }
            let stats = ChatStats.compute(messages, timeZone: selection.timeZone)

            var lines = [
                "Chat:      \(chat.title)",
                "ID:        \(chat.id)",
                "Type:      \(chat.type)",
                "Messages:  \(stats.counted) from \(stats.totals.count) sender(s)",
            ]
            if let first = stats.first, let last = stats.last {
                lines.append(
                    "Range:     \(ReportText.day(first, calendar: calendar)) -> "
                        + "\(ReportText.day(last, calendar: calendar)) (\(selection.zoneName))")
            }
            if stats.undated > 0 {
                lines.append("Note:      \(stats.undated) message(s) without a valid date were skipped")
            }
            lines.append(String(repeating: "=", count: 72))

            if printed > 0 { print("\n") }
            print((lines + stats.sections()).joined(separator: "\n"))
            printed += 1
        }
        if printed == 0 { Log.info("No messages match.") }
    }
}

enum Log {
    static func info(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
