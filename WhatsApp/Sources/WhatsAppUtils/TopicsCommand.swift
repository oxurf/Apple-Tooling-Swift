import ArgumentParser
import Foundation
import NaturalLanguage

private enum TopicSettings {
    static let minTopicMessages = 5  // a noun must occur in at least this many messages to be a topic
    static let maxPartiesShown = 5  // per topic; in big groups the rest are summarised
    static let languageSampleBytes = 100_000
    static let exampleLength = 110
}

private struct TopicMessage {
    let sender: String
    let day: String  // yyyy-MM-dd in local time (or UTC with --utc)
    let text: String
    let nouns: Set<String>  // distinct nouns (base forms) found in the message
}

struct TopicsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "topics",
        abstract: "List the most-discussed topics of one chat (needs --party).",
        discussion: "Topics are the most-mentioned nouns, found on-device with Apple's NaturalLanguage framework.")

    @OptionGroup var selection: SelectionOptions

    @Option(name: [.customShort("n"), .long], help: "Number of topics to list.")
    var limit = 15

    @Option(help: "Language of the chat, e.g. it, en (default: auto-detect).")
    var lang: String?

    @Option(help: "Comma-separated nouns to skip (case- and accent-insensitive).")
    var ignore: [String] = []

    mutating func validate() throws {
        if selection.party == nil { throw ValidationError("topics needs --party NAME.") }
        if limit < 1 { throw ValidationError("--limit must be at least 1.") }
    }

    func run() throws {
        let (store, chats) = try selection.load()
        guard let chat = chats.first else { return }
        let calendar = ReportText.calendar(selection.timeZone)

        var prepared: [(sender: String, text: String, day: String)] = []
        for message in try selection.messages(of: chat, in: store) {
            guard let date = message.date else { continue }
            let text = cleanText(message.text)
            if !text.isEmpty {
                prepared.append((message.sender, text, ReportText.day(date, calendar: calendar)))
            }
        }
        guard !prepared.isEmpty else { throw ToolError.message("no analysable text messages in this chat") }

        let (language, languageSource) = try resolveLanguage(requested: lang, texts: prepared.map { $0.text })
        let ignored = Set(ignore.flatMap { $0.split(separator: ",") }.map { fold(String($0)) })

    let wordSchemes = NLTagger.availableTagSchemes(for: .word, language: language)
    let canTagNouns = wordSchemes.contains(.lexicalClass)
    let canLemmatize = wordSchemes.contains(.lemma)
    if !canTagNouns {
        fputs(
            "warning: no part-of-speech model for '\(language.rawValue)'; falling back to all longer words as topics (low quality)\n",
            stderr)
    }
    let minimumLength = canTagNouns ? 3 : 5

    let wordTagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
    var messages: [TopicMessage] = []
    messages.reserveCapacity(prepared.count)

    for item in prepared {
        let text = item.text
        let range = text.startIndex..<text.endIndex

        var nouns = Set<String>()
        wordTagger.string = text
        wordTagger.setLanguage(language, range: range)
        wordTagger.enumerateTags(
            in: range, unit: .word, scheme: .lexicalClass,
            options: [.omitPunctuation, .omitWhitespace, .omitOther]
        ) { tag, tokenRange in
            if canTagNouns && tag != .noun { return true }
            var key = String(text[tokenRange])
            if canLemmatize,
                let lemma = wordTagger.tag(at: tokenRange.lowerBound, unit: .word, scheme: .lemma)
                    .0?.rawValue,
                !lemma.isEmpty
            {
                key = lemma
            }
            key = key.lowercased()
            if key.count >= minimumLength,
                !key.contains(where: \.isNumber),
                !ignored.contains(fold(key))
            {
                nouns.insert(key)
            }
            return true
        }

        messages.append(
            TopicMessage(sender: item.sender, day: item.day, text: text, nouns: nouns))
    }

        print(
            topicsReport(
                chat: chat, messages: messages, language: language, languageSource: languageSource,
                limit: limit, zone: selection.zoneName))
    }
}

/// Collapses newlines and drops URLs so each message is one clean paragraph.
private func cleanText(_ raw: String) -> String {
    raw.components(separatedBy: .newlines)
        .joined(separator: " ")
        .split(separator: " ")
        .filter { !$0.hasPrefix("http") && !$0.hasPrefix("www.") }
        .joined(separator: " ")
}

private func percent(_ share: Double) -> String { String(format: "%.0f%%", share * 100) }

private func resolveLanguage(requested: String?, texts: [String]) throws -> (
    language: NLLanguage, source: String
) {
    if let requested {
        return (NLLanguage(rawValue: requested.lowercased()), "set with --lang")
    }
    var sample = ""
    var bytes = 0
    for text in texts {
        sample += text + "\n"
        bytes += text.utf8.count + 1
        if bytes >= TopicSettings.languageSampleBytes { break }
    }
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(sample)
    guard let language = recognizer.dominantLanguage else {
        throw ToolError.message(
            "could not detect the chat language; pass it explicitly, e.g. --lang it")
    }
    return (language, "auto-detected")
}

private func topicsReport(
    chat: Chat, messages: [TopicMessage], language: NLLanguage, languageSource: String,
    limit: Int, zone: String
) -> String {
    let languageName =
        Locale(identifier: "en").localizedString(forLanguageCode: language.rawValue)
        ?? language.rawValue
    var lines: [String] = [
        "Chat:      \(chat.title)",
        "ID:        \(chat.id)",
        "Topics:    NaturalLanguage noun extraction, on-device | language: \(languageName) (\(languageSource))",
        "Messages:  \(messages.count) text messages analysed",
        "Range:     \(messages.first?.day ?? "?") -> \(messages.last?.day ?? "?") (\(zone))",
        String(repeating: "=", count: 72),
    ]

    // noun -> positions in `messages` (already in chronological order)
    var mentions: [String: [Int]] = [:]
    for (index, message) in messages.enumerated() {
        for noun in message.nouns { mentions[noun, default: []].append(index) }
    }
    let ranked =
        mentions
        .filter { $0.value.count >= TopicSettings.minTopicMessages }
        .sorted { left, right in
            left.value.count != right.value.count
                ? left.value.count > right.value.count : left.key < right.key
        }
        .prefix(limit)

    guard !ranked.isEmpty else {
        lines.append(
            "No noun appears in at least \(TopicSettings.minTopicMessages) messages; nothing to report."
        )
        return lines.joined(separator: "\n")
    }

    lines.append(
        "Top \(ranked.count) topics: nouns found in the most messages (a message counts once per topic)"
    )

    for (rank, entry) in ranked.enumerated() {
        let indices = entry.value
        var perSender: [String: Int] = [:]
        var perMonth: [String: Int] = [:]
        for index in indices {
            perSender[messages[index].sender, default: 0] += 1
            perMonth[String(messages[index].day.prefix(7)), default: 0] += 1
        }
        let firstDay = indices.first.map { messages[$0].day } ?? "?"
        let lastDay = indices.last.map { messages[$0].day } ?? "?"
        let peak = perMonth.sorted(by: ReportText.byCountThenName).first
        let peakText = peak.map { "peak \($0.key) (\($0.value))" } ?? ""

        lines.append("")
        lines.append(
            "\(ReportText.padLeft(String(rank + 1), 2)). \(entry.key)  -  \(indices.count) messages  |  \(firstDay) -> \(lastDay)  |  \(peakText)"
        )

        let senders = perSender.sorted(by: ReportText.byCountThenName)
        var parts: [String] = []
        for (sender, count) in senders.prefix(TopicSettings.maxPartiesShown) {
            parts.append(
                "\(ReportText.clip(sender, 18)) \(count) (\(percent(Double(count) / Double(indices.count))))")
        }
        if senders.count > TopicSettings.maxPartiesShown {
            parts.append("+\(senders.count - TopicSettings.maxPartiesShown) more")
        }
        lines.append("      \(parts.joined(separator: ", "))")

        // One example so the topic can be sanity-checked: the longest message mentioning it.
        if let example = indices.map({ messages[$0] }).max(by: { $0.text.count < $1.text.count }) {
            lines.append(
                "      e.g. [\(example.day)] \(ReportText.clip(example.sender, 18)): \"\(ReportText.clip(example.text, TopicSettings.exampleLength))\""
            )
        }
    }

    lines.append("")
    lines.append(
        "Topics are single nouns (base forms) found by NaturalLanguage's part-of-speech tagger.")
    lines.append(
        "Hide generic words with --ignore word1,word2 ; change the list length with --limit N.")
    return lines.joined(separator: "\n")
}

