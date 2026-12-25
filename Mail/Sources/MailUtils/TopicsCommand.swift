import ArgumentParser
import Foundation
import NaturalLanguage

private enum TopicSettings {
    static let minTopicMessages = 5
    static let maxPartiesShown = 5
    static let languageSampleBytes = 100_000
    static let exampleLength = 110
}

private struct TopicMessage {
    let sender: String
    let day: String
    let text: String
    var nouns: Set<String> = []
}

struct TopicsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "topics",
        abstract: "List the most-discussed topics in the threads of a --party address.",
        discussion: """
            Topics are the nouns found in the most emails, extracted on-device with Apple's \
            NaturalLanguage framework. Only the newly written text of each email is analysed \
            (quoted history and signatures are stripped), plus each thread's subject once. \
            Needs --party, and reads the .emlx files.
            """
    )

    @OptionGroup var selection: SelectionOptions
    @OptionGroup var report: ReportOptions

    @Option(name: [.customShort("n"), .long], help: "Number of topics to list.")
    var limit = 15

    @Option(help: "Language of the emails, e.g. it, en (default: auto-detect).")
    var lang: String?

    @Option(help: "Comma-separated nouns to skip (case- and accent-insensitive).")
    var ignore: [String] = []

    mutating func validate() throws {
        if selection.parties.isEmpty {
            throw ValidationError("topics needs --party ADDRESS.")
        }
        if limit < 1 {
            throw ValidationError("--limit must be at least 1.")
        }
    }

    func run() throws {
        let loaded = try selection.load()
        let messages = loaded.selectedMessages
        if messages.isEmpty {
            print("No matching threads found.")
            return
        }

        Log.info("Indexing .emlx files (this can take a while on large mailboxes)…")
        let locator = EmlxLocator(index: EmlxIndex(root: loaded.location.root))
        let label = report.senderLabeller(names: DisplayNames.collect(from: loaded.messages))
        let calendar = ReportText.calendar(report.timeZone)

        var prepared: [TopicMessage] = []
        var seenThreads = Set<Int64>()
        var missingBodies = 0

        for message in messages {
            var parts: [String] = []
            let threadKey = message.conversationID > 0 ? message.conversationID : -message.primaryRowID
            let isFirstOfThread = seenThreads.insert(threadKey).inserted

            let parsed = locator.locate(message).flatMap {
                try? EmlxReader.parse(url: $0, stripHTMLQuotes: true)
            }
            if isFirstOfThread {
                let subject = TextTools.oneLine(message.subject).replacingOccurrences(
                    of: #"^(\s*(re|fwd?|aw|sv|wg)\s*:\s*)+"#, with: "",
                    options: [.regularExpression, .caseInsensitive])
                if !subject.isEmpty { parts.append(subject + ".") }
            }
            if let parsed {
                parts.append(QuoteStripper.newText(parsed.body))
            } else {
                missingBodies += 1
            }

            // One clean paragraph, without links and addresses.
            let text = parts.joined(separator: "\n")
                .split(whereSeparator: \.isWhitespace)
                .filter { !$0.contains("://") && !$0.contains("www.") && !$0.contains("@") }
                .joined(separator: " ")
            if text.isEmpty { continue }
            prepared.append(
                TopicMessage(
                    sender: label(message),
                    day: ReportText.day(message.date, calendar: calendar),
                    text: text))
        }

        guard !prepared.isEmpty else {
            throw ExportError.io("No analysable text in the selected emails.")
        }

        let (language, languageSource) = try resolveLanguage(prepared.map(\.text))
        extractNouns(&prepared, language: language)

        let languageName = Locale(identifier: "en")
            .localizedString(forLanguageCode: language.rawValue) ?? language.rawValue
        var lines = loaded.selectionDescription
        lines.append(
            "Topics:    NaturalLanguage noun extraction, on-device | language: \(languageName) (\(languageSource))")
        lines.append("Emails:    \(prepared.count) analysed, \(missingBodies) without a body file")
        lines.append(
            "Range:     \(prepared.first?.day ?? "?") -> \(prepared.last?.day ?? "?") (\(report.zoneName))")
        lines.append(String(repeating: "=", count: 72))
        lines += rankedTopics(prepared)
        print(lines.joined(separator: "\n"))
    }

    private func resolveLanguage(_ texts: [String]) throws -> (NLLanguage, String) {
        if let lang { return (NLLanguage(rawValue: lang.lowercased()), "set with --lang") }
        var sample = ""
        for text in texts {
            sample += text + "\n"
            if sample.utf8.count >= TopicSettings.languageSampleBytes { break }
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let language = recognizer.dominantLanguage else {
            throw ExportError.io("Could not detect the language; pass it explicitly, e.g. --lang it")
        }
        return (language, "auto-detected")
    }

    private static func fold(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractNouns(_ messages: inout [TopicMessage], language: NLLanguage) {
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

        for index in messages.indices {
            let text = messages[index].text
            let range = text.startIndex..<text.endIndex
            var nouns = Set<String>()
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
                    !ignored.contains(Self.fold(key))
                {
                    nouns.insert(key)
                }
                return true
            }
            messages[index].nouns = nouns
        }
    }

    private func rankedTopics(_ messages: [TopicMessage]) -> [String] {
        var mentions: [String: [Int]] = [:]
        for (index, message) in messages.enumerated() {
            for noun in message.nouns { mentions[noun, default: []].append(index) }
        }
        let ranked = mentions
            .filter { $0.value.count >= TopicSettings.minTopicMessages }
            .sorted {
                $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key
            }
            .prefix(limit)

        guard !ranked.isEmpty else {
            return ["No noun appears in at least \(TopicSettings.minTopicMessages) emails; nothing to report."]
        }

        var lines = ["Top \(ranked.count) topics: nouns found in the most emails (an email counts once per topic)"]
        for (rank, entry) in ranked.enumerated() {
            let found = entry.value.map { messages[$0] }
            var perSender: [String: Int] = [:]
            var perMonth: [String: Int] = [:]
            for message in found {
                perSender[message.sender, default: 0] += 1
                perMonth[String(message.day.prefix(7)), default: 0] += 1
            }
            let peak = perMonth.sorted(by: ReportText.byCountThenName).first
            lines.append("")
            lines.append(
                "\(ReportText.padLeft(String(rank + 1), 2)). \(entry.key)  -  \(found.count) emails  |  "
                    + "\(found.first?.day ?? "?") -> \(found.last?.day ?? "?")"
                    + (peak.map { "  |  peak \($0.key) (\($0.value))" } ?? ""))

            let senders = perSender.sorted(by: ReportText.byCountThenName)
            var parts = senders.prefix(TopicSettings.maxPartiesShown).map { sender, count in
                let share = String(format: "%.0f%%", Double(count) * 100 / Double(found.count))
                return "\(ReportText.clip(sender, 40)) \(count) (\(share))"
            }
            if senders.count > TopicSettings.maxPartiesShown {
                parts.append("+\(senders.count - TopicSettings.maxPartiesShown) more")
            }
            lines.append("      \(parts.joined(separator: ", "))")

            if let example = found.max(by: { $0.text.count < $1.text.count }) {
                lines.append(
                    "      e.g. [\(example.day)] \(ReportText.clip(example.sender, 40)): "
                        + "\"\(ReportText.clip(example.text, TopicSettings.exampleLength))\"")
            }
        }
        return lines
    }
}
