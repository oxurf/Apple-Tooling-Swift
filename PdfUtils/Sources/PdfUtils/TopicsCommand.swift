import ArgumentParser
import Foundation
import NaturalLanguage

private let languageSampleBytes = 100_000

struct TopicsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "topics",
        abstract: "List the most-discussed topics in the PDFs of a folder.",
        discussion: """
            Topics are the nouns found on the most pages, across all the PDFs, extracted \
            on-device with Apple's NaturalLanguage framework. Scanned pages are read with \
            on-device OCR.
            """)

    @Argument(help: "Folder holding the PDFs, searched at any depth.")
    var folder: String

    @Option(name: [.customShort("n"), .long], help: "Number of topics to list.")
    var limit = 15

    @Option(help: "Language of the documents, e.g. it, en (default: auto-detect).")
    var lang: String?

    @Option(help: "Comma-separated nouns to skip (case- and accent-insensitive).")
    var ignore: [String] = []

    mutating func validate() throws {
        if limit < 1 {
            throw ValidationError("--limit must be at least 1.")
        }
    }

    func run() throws {
        let corpus = try PdfReader.load(folder: folder, ocrLanguage: lang)
        var pages = corpus.pages.compactMap { page -> TopicPage? in
            let text = TextCleaner.paragraph(page.text)
            return text.isEmpty ? nil : TopicPage(document: page.document, page: page.page, text: text)
        }
        guard !pages.isEmpty else { throw PdfError.message("No analysable text in the PDFs.") }

        let (language, languageSource) = try resolveLanguage(pages.map(\.text))
        extractNouns(&pages, language: language)

        let languageName = Locale(identifier: "en")
            .localizedString(forLanguageCode: language.rawValue) ?? language.rawValue
        var lines = [
            "Folder:    \(folder)",
            "Topics:    NaturalLanguage noun extraction, on-device | language: \(languageName) (\(languageSource))",
            "Documents: \(corpus.documents) read, \(corpus.skippedDocuments) skipped",
            "Pages:     \(pages.count) analysed (\(corpus.ocrPages) via OCR), \(corpus.emptyPages) without text",
            String(repeating: "=", count: 72),
        ]
        lines += TopicReport.lines(pages, limit: limit)
        print(lines.joined(separator: "\n"))
    }

    private func resolveLanguage(_ texts: [String]) throws -> (NLLanguage, String) {
        if let lang { return (NLLanguage(rawValue: lang.lowercased()), "set with --lang") }
        var sample = ""
        for text in texts {
            sample += text + "\n"
            if sample.utf8.count >= languageSampleBytes { break }
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let language = recognizer.dominantLanguage else {
            throw PdfError.message("Could not detect the language; pass it explicitly, e.g. --lang it")
        }
        return (language, "auto-detected")
    }

    private static func fold(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractNouns(_ pages: inout [TopicPage], language: NLLanguage) {
        let schemes = NLTagger.availableTagSchemes(for: .word, language: language)
        let canTagNouns = schemes.contains(.lexicalClass)
        let canLemmatize = schemes.contains(.lemma)
        if !canTagNouns {
            Log.info(
                "warning: no part-of-speech model for '\(language.rawValue)'; falling back to all longer words as topics (low quality)")
        }
        let minimumLength = canTagNouns ? 3 : 5
        let ignored = Set(
            ignore.flatMap { $0.split(separator: ",") }.map { Self.fold(String($0)) })
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])

        for index in pages.indices {
            let text = pages[index].text
            let range = text.startIndex..<text.endIndex
            var nouns: [String: String.Index] = [:]
            tagger.string = text
            tagger.setLanguage(language, range: range)
            tagger.enumerateTags(
                in: range, unit: .word, scheme: .lexicalClass,
                options: [.omitPunctuation, .omitWhitespace, .omitOther]
            ) { tag, tokenRange in
                if canTagNouns && tag != .noun { return true }
                var key = String(text[tokenRange])
                if canLemmatize,
                    let lemma = tagger.tag(at: tokenRange.lowerBound, unit: .word, scheme: .lemma)
                        .0?.rawValue,
                    !lemma.isEmpty
                {
                    key = lemma
                }
                key = key.lowercased()
                if key.count >= minimumLength, !key.contains(where: \.isNumber),
                    !ignored.contains(Self.fold(key)), nouns[key] == nil
                {
                    nouns[key] = tokenRange.lowerBound
                }
                return true
            }
            pages[index].nouns = nouns
        }
    }
}
