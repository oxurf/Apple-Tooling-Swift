import ArgumentParser
import Foundation
import NaturalLanguage

/// The options of every `topics` command.
public struct TopicOptions: ParsableArguments {
    @Option(
        name: [.customShort("n"), .long],
        help: ArgumentHelp("Number of topics to list.", valueName: "n"))
    public var limit = 15

    @Option(
        help: ArgumentHelp("Language of the text, e.g. it, en (default: auto-detect).", valueName: "code"))
    public var lang: String?

    @Option(
        help: ArgumentHelp(
            "Comma-separated nouns to skip (case- and accent-insensitive). Repeatable.",
            valueName: "words"))
    public var ignore: [String] = []

    public init() {}

    public func validate() throws {
        if limit < 1 { throw ValidationError("--limit must be at least 1.") }
    }
}

/// One message, email or page.
public struct TopicItem {
    /// Who wrote it, or the document it is in.
    public let source: String
    /// yyyy-MM-dd, or nil if the items have no dates.
    public let day: String?
    /// Where an example comes from, if that is more than the source and the day.
    public let place: String?
    public let text: String
    /// Distinct nouns (base forms), each with where it first occurs in `text`.
    public var nouns: [String: String.Index] = [:]

    public init(source: String, day: String? = nil, place: String? = nil, text: String) {
        self.source = source
        self.day = day
        self.place = place
        self.text = text
    }
}

/// Finds nouns on-device and ranks them by the number of items that mention them.
public struct TopicReport {
    static let minItems = 5
    static let maxSourcesShown = 5
    static let exampleLength = 110
    private static let languageSampleBytes = 100_000

    let noun: ItemNoun
    let maxSourceLength: Int
    private let options: TopicOptions

    /// - Parameter maxSourceLength: longer senders are clipped.
    public init(_ noun: ItemNoun, options: TopicOptions, maxSourceLength: Int = .max) {
        self.noun = noun
        self.options = options
        self.maxSourceLength = maxSourceLength
    }

    /// The header line about the method and the report itself. `items` must be in the order in
    /// which the first and last mention are to be reported.
    public func make(_ items: [TopicItem]) throws -> (method: String, lines: [String]) {
        let (language, source) = try resolveLanguage(items)
        let name = Locale(identifier: "en").localizedString(forLanguageCode: language.rawValue)
            ?? language.rawValue
        return (
            "Topics:    NaturalLanguage noun extraction, on-device | language: \(name) (\(source))",
            lines(extractingNouns(from: items, language: language))
        )
    }

    private func resolveLanguage(_ items: [TopicItem]) throws -> (NLLanguage, String) {
        if let lang = options.lang { return (NLLanguage(rawValue: lang.lowercased()), "set with --lang") }
        var sample = ""
        for item in items {
            sample += item.text + "\n"
            if sample.utf8.count >= Self.languageSampleBytes { break }
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let language = recognizer.dominantLanguage else {
            throw ToolError.message("could not detect the language; pass it explicitly, e.g. --lang it")
        }
        return (language, "auto-detected")
    }

    private func extractingNouns(from items: [TopicItem], language: NLLanguage) -> [TopicItem] {
        let schemes = NLTagger.availableTagSchemes(for: .word, language: language)
        let canTagNouns = schemes.contains(.lexicalClass)
        let canLemmatize = schemes.contains(.lemma)
        if !canTagNouns {
            Log.warning(
                "no part-of-speech model for '\(language.rawValue)'; falling back to all longer words as topics (low quality)")
        }
        let minimumLength = canTagNouns ? 3 : 5
        let ignored = Set(options.ignore.flatMap { $0.split(separator: ",") }.map { fold(String($0)) })
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])

        return items.map { item in
            var item = item
            let text = item.text
            let range = text.startIndex..<text.endIndex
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
                    !ignored.contains(fold(key)), item.nouns[key] == nil
                {
                    item.nouns[key] = tokenRange.lowerBound
                }
                return true
            }
            return item
        }
    }

    /// Items whose nouns are known.
    func lines(_ items: [TopicItem]) -> [String] {
        var mentions: [String: [Int]] = [:]
        for (index, item) in items.enumerated() {
            for key in item.nouns.keys { mentions[key, default: []].append(index) }
        }
        let ranked = mentions
            .filter { $0.value.count >= Self.minItems }
            .sorted {
                $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key
            }
            .prefix(options.limit)

        guard !ranked.isEmpty else {
            return [
                "No noun appears \(noun.preposition) at least \(Self.minItems) \(noun.plural); nothing to report."
            ]
        }

        var lines = [
            "Top \(ranked.count) topics: nouns found \(noun.preposition) the most \(noun.plural) "
                + "(\(noun.article) \(noun.singular) counts once per topic)"
        ]
        for (rank, entry) in ranked.enumerated() {
            let found = entry.value.map { items[$0] }
            lines.append("")
            lines.append(
                "\(ReportText.padLeft(String(rank + 1), 2)). \(entry.key)  -  \(found.count) \(noun.plural)"
                    + summary(found))

            let sources = Dictionary(grouping: found, by: \.source).mapValues(\.count)
                .sorted(by: ReportText.byCountThenName)
            var parts = sources.prefix(Self.maxSourcesShown).map { source, count in
                let share = String(format: "%.0f%%", Double(count) * 100 / Double(found.count))
                return "\(ReportText.clip(source, maxSourceLength)) \(count) (\(share))"
            }
            if sources.count > Self.maxSourcesShown {
                parts.append("+\(sources.count - Self.maxSourcesShown) more")
            }
            lines.append("      \(parts.joined(separator: ", "))")

            // One example so the topic can be sanity-checked: from the longest item with it.
            if let example = found.max(by: { $0.text.count < $1.text.count }),
                let position = example.nouns[entry.key]
            {
                let place = example.place.map { "[\($0)]" }
                    ?? "[\(example.day ?? "?")] \(ReportText.clip(example.source, maxSourceLength)):"
                let snippet = Self.snippet(example.text, around: position, length: Self.exampleLength)
                lines.append("      e.g. \(place) \"\(snippet)\"")
            }
        }
        lines += [
            "",
            "Topics are single nouns (base forms) found by NaturalLanguage's part-of-speech tagger.",
            "Hide generic words with --ignore word1,word2 ; change the list length with --limit N.",
        ]
        return lines
    }

    /// First and last mention and the busiest month, or the number of documents without dates.
    private func summary(_ found: [TopicItem]) -> String {
        guard let first = found.first?.day, let last = found.last?.day else {
            return " in \(Set(found.map(\.source)).count) document(s)"
        }
        let perMonth = Dictionary(grouping: found) { String(($0.day ?? "?").prefix(7)) }.mapValues(\.count)
        let peak = perMonth.sorted(by: ReportText.byCountThenName).first
        return "  |  \(first) -> \(last)" + (peak.map { "  |  peak \($0.key) (\($0.value))" } ?? "")
    }

    /// About `length` characters of `text`: the start if the word is there, otherwise around it.
    static func snippet(_ text: String, around index: String.Index, length: Int) -> String {
        let lead = text.distance(from: text.startIndex, to: index)
        let start = lead < length * 2 / 3 ? text.startIndex : text.index(index, offsetBy: -(length / 3))
        let end = text.index(start, offsetBy: length, limitedBy: text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "…" : "") + String(text[start..<end])
            + (end < text.endIndex ? "…" : "")
    }
}
