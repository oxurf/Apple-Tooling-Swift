import Foundation

/// What a report counts, for its wording.
public struct ItemNoun {
    public let singular: String
    public let plural: String
    let article: String
    /// "in" a message, "on" a page.
    let preposition: String

    public static let message = ItemNoun(singular: "message", plural: "messages", article: "a", preposition: "in")
    public static let email = ItemNoun(singular: "email", plural: "emails", article: "an", preposition: "in")
    public static let page = ItemNoun(singular: "page", plural: "pages", article: "a", preposition: "on")
}

/// Date and text helpers for the reports.
public enum ReportText {
    public static let rule = String(repeating: "=", count: 72)

    public static func padLeft(_ value: String, _ width: Int) -> String {
        String(repeating: " ", count: max(0, width - value.count)) + value
    }

    public static func padRight(_ value: String, _ width: Int) -> String {
        value + String(repeating: " ", count: max(0, width - value.count))
    }

    public static func clip(_ value: String, _ limit: Int) -> String {
        value.count <= limit ? value : String(value.prefix(limit - 1)) + "…"
    }

    /// Replaces newlines and tabs, so that a value stays in its row and column.
    public static func singleLine(_ text: String) -> String {
        text.components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: "\t")))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public static func byCountThenName(_ a: (key: String, value: Int), _ b: (key: String, value: Int)) -> Bool {
        a.value != b.value ? a.value > b.value : a.key < b.key
    }

    /// ISO 8601 calendar: weeks run Monday-Sunday.
    public static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        return calendar
    }

    public static func day(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// Formats dates in one time zone.
public struct DateFormat {
    private let isoFormatter: ISO8601DateFormatter
    private let secondsFormatter: DateFormatter
    private let fileStampFormatter: DateFormatter

    public init(timeZone: TimeZone) {
        isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime]
        isoFormatter.timeZone = timeZone
        func formatter(_ pattern: String) -> DateFormatter {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = timeZone
            formatter.dateFormat = pattern
            return formatter
        }
        secondsFormatter = formatter("yyyy-MM-dd HH:mm:ss")
        fileStampFormatter = formatter("yyyy-MM-dd_HHmmss")
    }

    /// 2024-03-02T10:15:00+01:00, or 2024-03-02T09:15:00Z in UTC.
    public func iso(_ date: Date) -> String { isoFormatter.string(from: date) }
    /// 2024-03-02 10:15:00
    public func seconds(_ date: Date) -> String { secondsFormatter.string(from: date) }
    /// 2024-03-02
    public func day(_ date: Date) -> String { String(seconds(date).prefix(10)) }
    /// 2024-03-02_101500, which sorts chronologically and is safe in file names.
    public func fileStamp(_ date: Date) -> String { fileStampFormatter.string(from: date) }
}
