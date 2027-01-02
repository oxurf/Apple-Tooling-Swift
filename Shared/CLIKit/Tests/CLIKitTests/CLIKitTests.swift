import XCTest

@testable import CLIKit

private let utc = TimeZone(secondsFromGMT: 0)!

final class DateTests: XCTestCase {
    func testAcceptedFormats() throws {
        let day = try XCTUnwrap(DateInput(argument: "2024-03-02")?.parse(in: utc))
        XCTAssertTrue(day.dateOnly)
        let iso = try XCTUnwrap(DateInput(argument: "2024-03-02T09:15:00Z")?.parse(in: utc))
        XCTAssertFalse(iso.dateOnly)
        XCTAssertEqual(iso.date.timeIntervalSince1970, 1_709_370_900)
        XCTAssertNotNil(DateInput(argument: "2024-03-02T09:15:00.250Z"))
        XCTAssertEqual(DateInput(argument: "2024-03-02 09:15")?.parse(in: utc)?.dateOnly, false)
        for bad in ["yesterday", "", "23/10/2026", "2026-13-01", "2026-02-30"] {
            XCTAssertNil(DateInput(argument: bad), bad)
        }
    }

    func testWindowIncludesTheWholeToDay() {
        let day = DateInput(argument: "2026-01-05")
        let window = DateWindow(from: day, to: day, timeZone: utc)
        XCTAssertTrue(window.contains(Date(timeIntervalSince1970: 1_767_571_200)))
        XCTAssertTrue(window.contains(Date(timeIntervalSince1970: 1_767_657_599)))
        XCTAssertFalse(window.contains(Date(timeIntervalSince1970: 1_767_657_600)))
        XCTAssertFalse(window.contains(nil))
        XCTAssertTrue(DateWindow().contains(nil))
    }

    func testOptions() throws {
        let options = try DateOptions.parse(["--date", "2026-01-05", "--utc"])
        XCTAssertEqual(options.window.lower?.timeIntervalSince1970, 1_767_571_200)
        XCTAssertEqual(options.window.upper?.timeIntervalSince1970, 1_767_657_600)
        XCTAssertEqual(options.rangeDescription, "on 2026-01-05")

        XCTAssertThrowsError(try DateOptions.parse(["--date", "2026-01-05", "--to", "2026-01-06"]))
        XCTAssertThrowsError(try DateOptions.parse(["--date", "2026-01-05 10:00"]))
        XCTAssertThrowsError(try DateOptions.parse(["--from", "2026-01-06", "--to", "2026-01-05"]))
        // From 10:00 until the end of the same day.
        XCTAssertNoThrow(try DateOptions.parse(["--from", "2026-01-05 10:00", "--to", "2026-01-05"]))
    }

    func testFormatsInItsTimeZone() {
        let date = Date(timeIntervalSince1970: 1_709_370_900)
        XCTAssertEqual(DateFormat(timeZone: utc).iso(date), "2024-03-02T09:15:00Z")
        let rome = DateFormat(timeZone: TimeZone(identifier: "Europe/Rome")!)
        XCTAssertEqual(rome.iso(date), "2024-03-02T10:15:00+01:00")
        XCTAssertEqual(rome.fileStamp(date), "2024-03-02_101500")
        XCTAssertEqual(rome.day(date), "2024-03-02")
    }
}

final class LegacyArgumentsTests: XCTestCase {
    func testInsertsOnlyBeforeOptionsOfTheSubcommand() {
        func inserted(_ arguments: String...) -> [String] {
            LegacyArguments.inserting("export", in: arguments)
        }
        XCTAssertEqual(inserted("--party", "Ana"), ["export", "--party", "Ana"])
        XCTAssertEqual(inserted("-o", "x"), ["export", "-o", "x"])
        XCTAssertEqual(inserted("list", "--utc"), ["list", "--utc"])
        XCTAssertEqual(inserted("--version"), ["--version"])
        XCTAssertEqual(inserted("--help"), ["--help"])
        XCTAssertEqual(inserted("--generate-completion-script", "zsh"), ["--generate-completion-script", "zsh"])
        XCTAssertEqual(inserted(), [])
    }
}

final class ListOutputTests: XCTestCase {
    func testValidWithoutRows() throws {
        XCTAssertEqual(try ListOutput.json([String]()), "[]")
        XCTAssertEqual(ListOutput.tsv(header: ["count", "title"], rows: []), "count\ttitle")
    }

    func testValuesStayInTheirColumn() {
        XCTAssertEqual(
            ListOutput.tsv(header: ["count", "title"], rows: [["1", "a\tb\nc"]]), "count\ttitle\n1\ta b c")
        XCTAssertEqual(
            ListOutput.table(header: ["N", "TITLE"], rows: [["10", "a\nb"]]), " N  TITLE\n10  a b")
    }

    func testSorting() {
        typealias Item = (title: String, count: Int, date: Date?)
        let items: [Item] = [
            ("b", 1, nil), ("C", 3, Date(timeIntervalSince1970: 1)), ("a", 1, Date(timeIntervalSince1970: 2)),
        ]
        func order(_ key: String) -> String {
            SortKey(argument: key)!.sorted(
                items, title: { $0.title }, count: { $0.count }, first: { $0.date }, last: { $0.date }
            ).map(\.title).joined()
        }
        XCTAssertEqual(order("last"), "aCb")
        XCTAssertEqual(order("first"), "Cab")
        XCTAssertEqual(order("count"), "Cab")
        XCTAssertEqual(order("title"), "abC")
        XCTAssertEqual(order("name"), "abC")
        XCTAssertEqual(order("subject"), "abC")
        XCTAssertNil(SortKey(argument: "size"))
    }
}

final class SenderStatsTests: XCTestCase {
    func testBucketsByDayIsoWeekAndMonth() {
        let stats = SenderStats(
            [
                (date: nil, sender: "a"),
                (date: Date(timeIntervalSince1970: 1_767_567_600), sender: "a"),  // Sunday 2026-01-04 23:00 UTC
                (date: Date(timeIntervalSince1970: 1_767_571_200), sender: "b"),  // Monday 2026-01-05 00:00 UTC
            ], timeZone: utc)
        XCTAssertEqual(stats.counted, 2)
        XCTAssertEqual(stats.undated, 1)
        XCTAssertEqual(stats.daily.keys.sorted(), ["2026-01-04", "2026-01-05"])
        XCTAssertEqual(stats.weekly.keys.sorted(), ["2026-W01 (2025-12-29)", "2026-W02 (2026-01-05)"])
        XCTAssertEqual(stats.monthly["2026-01"], ["a": 1, "b": 1])
        XCTAssertTrue(stats.sections(.email).contains("Emails per month"))
    }
}

final class TopicReportTests: XCTestCase {
    private func item(_ source: String, day: String? = nil, place: String? = nil, _ text: String) -> TopicItem {
        var item = TopicItem(source: source, day: day, place: place, text: text)
        if let range = text.range(of: "pump") { item.nouns["pump"] = range.lowerBound }
        return item
    }

    private func report(_ noun: ItemNoun, _ items: [TopicItem]) throws -> String {
        try TopicReport(noun, options: TopicOptions.parse([])).lines(items).joined(separator: "\n")
    }

    func testPagesAcrossDocuments() throws {
        let pages = (1...4).map { item("a.pdf", place: "a.pdf p. \($0)", "the pump failed") }
            + [item("b.pdf", place: "b.pdf p. 1", "a new pump")]
        let text = try report(.page, pages)
        XCTAssertTrue(text.contains("1. pump  -  5 pages in 2 document(s)"))
        XCTAssertTrue(text.contains("a.pdf 4 (80%), b.pdf 1 (20%)"))
        XCTAssertTrue(text.contains("e.g. [a.pdf p. 1] \"the pump failed\""))
    }

    func testDatedItemsShowRangeAndPeak() throws {
        let items = (1...5).map { item("Ana", day: "2026-0\($0 < 3 ? 1 : 2)-0\($0)", "the pump failed") }
        let text = try report(.message, items)
        XCTAssertTrue(text.contains("5 messages  |  2026-01-01 -> 2026-02-05  |  peak 2026-02 (3)"))
        XCTAssertTrue(text.contains("e.g. [2026-01-01] Ana: \"the pump failed\""))
    }

    func testNeedsFiveItems() throws {
        XCTAssertEqual(
            try report(.page, [item("a.pdf", "the pump failed")]),
            "No noun appears on at least 5 pages; nothing to report.")
    }

    func testSnippetContainsTheWord() {
        let text = String(repeating: "word ", count: 100) + "pump end"
        let snippet = TopicReport.snippet(text, around: text.range(of: "pump")!.lowerBound, length: 110)
        XCTAssertTrue(snippet.hasPrefix("…") && snippet.contains("pump"))
        XCTAssertEqual(TopicReport.snippet("a pump", around: "a pump".range(of: "pump")!.lowerBound, length: 110), "a pump")
    }
}
