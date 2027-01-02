import AnalysisKit
import CoreGraphics
import CoreText
import Foundation
import XCTest

@testable import PdfUtils

// MARK: - Helpers

private func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("pdfutils-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

private func draw(_ text: String, size: CGFloat, at point: CGPoint, in context: CGContext) {
    let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
    let attributed = NSAttributedString(
        string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
    context.textPosition = point
    CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
}

private func makePDF(at url: URL, width: CGFloat, height: CGFloat, _ body: (CGContext) -> Void) throws {
    var box = CGRect(x: 0, y: 0, width: width, height: height)
    let context = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    body(context)
    context.endPDFPage()
    context.closePDF()
}

private func page(_ document: String, _ number: Int, _ text: String, noun: String) -> TopicPage {
    var page = TopicPage(document: document, page: number, text: text)
    if let range = text.range(of: noun) { page.nouns[noun] = range.lowerBound }
    return page
}

// MARK: - Finding files

final class PdfFinderTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = try makeTemporaryDirectory()
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func create(_ paths: String...) throws {
        for path in paths { try write("x", to: root.appendingPathComponent(path)) }
    }

    private func names(_ paths: String...) throws -> [String] {
        try PdfFinder.files(in: paths.map { root.appendingPathComponent($0).path }).map(\.name)
    }

    func testFindsPDFsAtAnyDepthAndSkipsHiddenOnes() throws {
        try create("b.PDF", "sub/deeper/a.pdf", "notes.txt", ".hidden.pdf", ".cache/c.pdf")

        XCTAssertEqual(try names(""), ["b.PDF", "sub/deeper/a.pdf"])
    }

    func testSeveralPathsPrefixTheFolderName() throws {
        try create("contracts/a.pdf", "invoices/2026/b.pdf", "lease.pdf")

        XCTAssertEqual(
            try names("contracts", "invoices", "lease.pdf"),
            ["contracts/a.pdf", "invoices/2026/b.pdf", "lease.pdf"])
    }

    func testClashingNamesGetMoreParentFolders() throws {
        try create("x/docs/a.pdf", "y/docs/a.pdf")

        XCTAssertEqual(try names("x/docs", "y/docs"), ["x/docs/a.pdf", "y/docs/a.pdf"])
    }

    func testAFileReachedTwiceIsListedOnce() throws {
        try create("sub/a.pdf")

        let found = try names("", "sub", "sub/a.pdf")
        XCTAssertEqual(found.count, 1)
        XCTAssertTrue(found[0].hasSuffix("sub/a.pdf"))
    }

    func testOneBadPathFailsTheRun() throws {
        try create("a.pdf", "notes.txt")

        XCTAssertThrowsError(try names("a.pdf", "nope"))
        XCTAssertThrowsError(try names("a.pdf", "notes.txt"))
    }
}

// MARK: - Text

final class TextCleanerTests: XCTestCase {
    func testRejoinsHyphenatedWordsOnly() {
        XCTAssertEqual(TextCleaner.tidy("docu-\nment"), "document")
        XCTAssertEqual(TextCleaner.tidy("Jean-\nPierre"), "Jean-\nPierre")
        XCTAssertEqual(TextCleaner.tidy("2019-\n2020"), "2019-\n2020")
    }

    func testParagraphDropsLinksAndAddresses() {
        XCTAssertEqual(
            TextCleaner.paragraph("see\nhttps://x.org or www.y.org,  mail a@b.com now"),
            "see or mail now")
    }
}

// MARK: - Topic ranking

final class TopicReportTests: XCTestCase {
    func testCountsPagesAcrossDocuments() {
        let pages = (1...4).map { page("a.pdf", $0, "the pump failed", noun: "pump") }
            + [page("b.pdf", 1, "a new pump", noun: "pump")]
        let report = TopicReport.lines(pages, limit: 15).joined(separator: "\n")

        XCTAssertTrue(report.contains("1. pump  -  5 pages in 2 document(s)"))
        XCTAssertTrue(report.contains("a.pdf 4 (80%), b.pdf 1 (20%)"))
        XCTAssertTrue(report.contains("e.g. [a.pdf p. 1] \"the pump failed\""))
    }

    func testNeedsFivePages() {
        let pages = (1...4).map { page("a.pdf", $0, "the pump failed", noun: "pump") }
        XCTAssertEqual(
            TopicReport.lines(pages, limit: 15),
            ["No noun appears on at least 5 pages; nothing to report."])
    }
}

// MARK: - Commands

final class AnalyseCommandTests: XCTestCase {
    func testNeedsAPathAndAQuestion() {
        XCTAssertThrowsError(try AnalyseCommand.parse(["-q", "why?"]))
        XCTAssertThrowsError(try AnalyseCommand.parse(["--path", "a"]))
        XCTAssertNoThrow(try AnalyseCommand.parse(["--path", "a", "-q", "why?"]))
    }

    func testSubjectAndDryRunOptions() throws {
        let command = try AnalyseCommand.parse([
            "--path", "a", "-q", "why?", "--dry-run", "--subject", "Ana López=Ana", "--subject", "Bob=Rob,Bobby",
        ])
        XCTAssertEqual(command.pseudonyms.subjects, ["Ana López=Ana", "Bob=Rob,Bobby"])
        XCTAssertTrue(command.pseudonyms.dryRun)
        XCTAssertThrowsError(try AnalyseCommand.parse(["--path", "a", "-q", "why?", "--subject", "=Ana"]))
        XCTAssertThrowsError(try AnalyseCommand.parse(["--path", "a", "-q", "why?", "--subjects-file", "/nonexistent.json"]))
    }

    func testPathRepeats() throws {
        let command = try TopicsCommand.parse(["--path", "a", "--path", "b"])
        XCTAssertEqual(command.input.paths, ["a", "b"])
    }

    /// What an unquoted wildcard after --path turns into must not be taken as anything else.
    func testRejectsStrayArguments() {
        XCTAssertThrowsError(try AnalyseCommand.parse(["--path", "a.pdf", "b.pdf", "-q", "why?"]))
        XCTAssertThrowsError(try TopicsCommand.parse(["--path", "a.pdf", "b.pdf"]))
    }

    func testAnonymisingKeepsPageNumbersAndWordsMatchingAFileName() throws {
        let context = AnalyseCommand.context(for: [
            PdfPageText(document: "budget.pdf", page: 3, text: "The budget grew.", viaOCR: false)
        ])
        let entry = try XCTUnwrap(ConversationAnonymizer.anonymize(context).context.entries.first)

        XCTAssertEqual(entry.timestamp, "page 3")
        XCTAssertEqual(entry.text, "The budget grew.")
        XCTAssertFalse(entry.conversation.contains("budget"))
        XCTAssertFalse(entry.sender.contains("budget"))
    }
}

// MARK: - Reading PDFs

final class PdfReaderTests: XCTestCase {
    func testReadsTheTextLayerAndSkipsABrokenFile() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try makePDF(at: root.appendingPathComponent("a.pdf"), width: 612, height: 792) {
            draw(
                "The quarterly maintenance agreement covers every pump in the plant.",
                size: 14, at: CGPoint(x: 40, y: 700), in: $0)
        }
        try write("not a pdf", to: root.appendingPathComponent("broken.pdf"))

        let corpus = try PdfReader.load(paths: [root.path])
        XCTAssertEqual(corpus.documents, 1)
        XCTAssertEqual(corpus.skippedDocuments, 1)
        XCTAssertEqual(corpus.pages.map(\.page), [1])
        XCTAssertFalse(corpus.pages[0].viaOCR)
        XCTAssertTrue(corpus.pages[0].text.contains("maintenance agreement"))
    }

    func testReadsAnImageOnlyPageWithOCR() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let bitmap = try XCTUnwrap(
            CGContext(
                data: nil, width: 1600, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        bitmap.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: 1600, height: 400))
        draw("INVOICE NUMBER SEVEN", size: 100, at: CGPoint(x: 80, y: 160), in: bitmap)
        let image = try XCTUnwrap(bitmap.makeImage())
        try makePDF(at: root.appendingPathComponent("scan.pdf"), width: 800, height: 200) {
            $0.draw(image, in: CGRect(x: 0, y: 0, width: 800, height: 200))
        }

        let corpus = try PdfReader.load(paths: [root.path])
        XCTAssertEqual(corpus.ocrPages, 1)
        XCTAssertTrue(corpus.pages[0].text.lowercased().contains("invoice"))
    }
}
