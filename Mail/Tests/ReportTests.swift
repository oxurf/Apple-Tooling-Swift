import XCTest

@testable import MailUtils

final class EmailStatsTests: XCTestCase {
    private let utc = TimeZone(secondsFromGMT: 0)!

    func testBucketsByDayIsoWeekAndMonth() {
        let stats = EmailStats.compute(
            [
                (timestamp: 0, sender: "a"),
                (timestamp: 1_767_567_600, sender: "a"),  // Sunday 2026-01-04 23:00 UTC
                (timestamp: 1_767_571_200, sender: "b"),  // Monday 2026-01-05 00:00 UTC
            ], timeZone: utc)

        XCTAssertEqual(stats.counted, 2)
        XCTAssertEqual(stats.undated, 1)
        XCTAssertEqual(stats.daily.keys.sorted(), ["2026-01-04", "2026-01-05"])
        XCTAssertEqual(
            stats.weekly.keys.sorted(), ["2026-W01 (2025-12-29)", "2026-W02 (2026-01-05)"])
        XCTAssertEqual(stats.monthly["2026-01"], ["a": 1, "b": 1])
    }
}

final class QuoteStripperTests: XCTestCase {
    func testKeepsInlineRepliesAroundQuotes() {
        let body = "Hi\nOn 3 Jan 2026, Bob wrote:\n> question?\nYes.\n> other?\nNo."
        XCTAssertEqual(QuoteStripper.newText(body), "Hi\nYes.\nNo.")
    }

    func testStopsAtUnmarkedHistory() {
        XCTAssertEqual(
            QuoteStripper.newText("Fine.\nOn 3 Jan 2026, Bob\n<bob@example.org> wrote:\nOld text"),
            "Fine.")
        XCTAssertEqual(
            QuoteStripper.newText("Fine.\nFrom: Bob\nSent: Monday\nOld text"), "Fine.")
        XCTAssertEqual(QuoteStripper.newText("Fine.\n-- \nBob, ACME"), "Fine.")
    }

    func testOrdinarySentencesSurvive() {
        let body = "On Monday we meet.\nFrom: now on, be early."
        XCTAssertEqual(QuoteStripper.newText(body), body)
    }

    func testNestedBlockquotesAreReplaced() {
        let html = "new<blockquote>a<blockquote>b</blockquote>c</blockquote>after"
        XCTAssertEqual(QuoteStripper.markBlockquotes(html), "new<br>&gt; <br>after")
    }
}
