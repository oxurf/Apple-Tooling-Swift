import ArgumentParser
import Foundation

public enum ListFormat: String, ExpressibleByArgument, CaseIterable {
    case table, tsv, json
}

/// The order of a `list`.
public enum SortKey: String, ExpressibleByArgument, CaseIterable {
    case last, first, count, title

    /// `name` and `subject` are what the tools called `title` before they shared this option.
    public init?(argument: String) {
        switch argument {
        case "name", "subject": self = .title
        default: self.init(rawValue: argument)
        }
    }

    public static let help: ArgumentHelp =
        "Order: last (most recent activity first), first (oldest start first), count (largest first) or title."

    /// Undated items come last.
    public func sorted<Item>(
        _ items: [Item], title: (Item) -> String, count: (Item) -> Int,
        first: (Item) -> Date?, last: (Item) -> Date?
    ) -> [Item] {
        items.map { (item: $0, title: title($0).lowercased()) }
            .sorted { a, b in
                switch self {
                case .last:
                    let (x, y) = (last(a.item) ?? .distantPast, last(b.item) ?? .distantPast)
                    if x != y { return x > y }
                case .first:
                    let (x, y) = (first(a.item) ?? .distantFuture, first(b.item) ?? .distantFuture)
                    if x != y { return x < y }
                case .count:
                    let (x, y) = (count(a.item), count(b.item))
                    if x != y { return x > y }
                case .title: break
                }
                return a.title < b.title
            }
            .map(\.item)
    }
}

/// Prints rows as text. TSV and JSON stay valid without rows: a header, or an empty array.
public enum ListOutput {
    /// - Parameter rightAligned: how many columns, from the left, hold numbers.
    public static func table(header: [String], rows: [[String]], rightAligned: Int = 1) -> String {
        let lines = [header] + rows.map { $0.map(ReportText.singleLine) }
        let widths = header.indices.map { column in lines.map { $0[column].count }.max() ?? 0 }
        return lines.map { cells in
            cells.enumerated().map { column, cell in
                if column < rightAligned { return ReportText.padLeft(cell, widths[column]) }
                return column == cells.count - 1 ? cell : ReportText.padRight(cell, widths[column])
            }.joined(separator: "  ")
        }.joined(separator: "\n")
    }

    public static func tsv(header: [String], rows: [[String]]) -> String {
        ([header] + rows.map { $0.map(ReportText.singleLine) })
            .map { $0.joined(separator: "\t") }
            .joined(separator: "\n")
    }

    public static func json<Row: Encodable>(_ rows: [Row]) throws -> String {
        if rows.isEmpty { return "[]" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(rows), as: UTF8.self)
    }
}
