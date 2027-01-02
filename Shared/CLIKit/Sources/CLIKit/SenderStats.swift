import Foundation

/// Items per sender per day, ISO week and month.
public struct SenderStats {
    public typealias Buckets = [String: [String: Int]]  // period label -> sender -> items

    public private(set) var daily: Buckets = [:]
    public private(set) var weekly: Buckets = [:]
    public private(set) var monthly: Buckets = [:]
    public private(set) var totals: [String: Int] = [:]
    public private(set) var counted = 0
    public private(set) var undated = 0
    public private(set) var first: Date?
    public private(set) var last: Date?

    /// `items` must be chronological.
    public init(_ items: [(date: Date?, sender: String)], timeZone: TimeZone) {
        let calendar = ReportText.calendar(timeZone)
        for item in items {
            guard let date = item.date else {
                undated += 1
                continue
            }
            let day = ReportText.day(date, calendar: calendar)
            let week = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
            let weekStart = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
            let weekLabel = String(format: "%04d-W%02d", week.yearForWeekOfYear ?? 0, week.weekOfYear ?? 0)
                + " (\(ReportText.day(weekStart, calendar: calendar)))"

            daily[day, default: [:]][item.sender, default: 0] += 1
            weekly[weekLabel, default: [:]][item.sender, default: 0] += 1
            monthly[String(day.prefix(7)), default: [:]][item.sender, default: 0] += 1
            totals[item.sender, default: 0] += 1
            counted += 1
            if first == nil { first = date }
            last = date
        }
    }

    /// With more senders than this, periods are printed as lists instead of a table.
    private static let tableSenderLimit = 6

    private var senders: [String] { totals.sorted(by: ReportText.byCountThenName).map(\.key) }

    public func sections(_ noun: ItemNoun) -> [String] {
        guard counted > 0 else { return ["No dated \(noun.plural) to count."] }
        var lines = ["", "Total per sender", "----------------"]
        let width = senders.map { min($0.count, 50) }.max() ?? 0
        for sender in senders {
            let count = totals[sender] ?? 0
            let share = String(format: "%.1f%%", Double(count) * 100 / Double(counted))
            lines.append(
                "\(ReportText.padRight(ReportText.clip(sender, 50), width))  "
                    + "\(ReportText.padLeft(String(count), 7))  \(ReportText.padLeft(share, 6))")
        }
        let title = noun.plural.capitalized
        lines += section("\(title) per day", "Date", daily)
        lines += section("\(title) per week (ISO, Mon-Sun)", "Week", weekly)
        lines += section("\(title) per month", "Month", monthly)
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
