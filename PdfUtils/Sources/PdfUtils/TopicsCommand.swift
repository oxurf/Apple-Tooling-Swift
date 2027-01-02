import ArgumentParser
import CLIKit
import Foundation

struct TopicsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "topics",
        abstract: "List the most-discussed topics.",
        discussion: """
            Topics are the nouns found on the most pages, across all the PDFs, extracted \
            on-device with Apple's NaturalLanguage framework. Scanned pages are read with \
            on-device OCR.
            """)

    @OptionGroup var input: PathOptions

    @OptionGroup var topics: TopicOptions

    func run() throws {
        let corpus = try PdfReader.load(paths: input.paths, ocrLanguage: topics.lang)
        let pages = corpus.pages.compactMap { page -> TopicItem? in
            let text = TextCleaner.paragraph(page.text)
            guard !text.isEmpty else { return nil }
            return TopicItem(source: page.document, place: "\(page.document) p. \(page.page)", text: text)
        }
        guard !pages.isEmpty else { throw noResults("No text found in the PDFs.") }

        let report = try TopicReport(.page, options: topics).make(pages)
        var lines = [
            "Paths:     \(input.paths.joined(separator: ", "))",
            report.method,
            "Documents: \(corpus.documents) read, \(corpus.skippedDocuments) skipped",
            "Pages:     \(pages.count) analysed (\(corpus.ocrPages) via OCR), \(corpus.emptyPages) without text",
            ReportText.rule,
        ]
        lines += report.lines
        print(lines.joined(separator: "\n"))
    }
}
