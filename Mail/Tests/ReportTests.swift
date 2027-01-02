import XCTest

@testable import MailUtils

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
