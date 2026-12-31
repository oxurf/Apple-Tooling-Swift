import Foundation

struct TopicPage {
    let document: String
    let page: Int
    let text: String
    /// Distinct nouns (base forms) on the page, each with where it first occurs in `text`.
    var nouns: [String: String.Index] = [:]
}

/// Ranks nouns by the number of pages they appear on, across all documents.
enum TopicReport {
    static let minTopicPages = 5
    static let maxDocumentsShown = 5
    static let exampleLength = 110

    static func lines(_ pages: [TopicPage], limit: Int) -> [String] {
        var mentions: [String: [Int]] = [:]
        for (index, page) in pages.enumerated() {
            for noun in page.nouns.keys { mentions[noun, default: []].append(index) }
        }
        let ranked = mentions
            .filter { $0.value.count >= minTopicPages }
            .sorted {
                $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key
            }
            .prefix(limit)

        guard !ranked.isEmpty else {
            return ["No noun appears on at least \(minTopicPages) pages; nothing to report."]
        }

        var lines = [
            "Top \(ranked.count) topics: nouns found on the most pages (a page counts once per topic)"
        ]
        for (rank, entry) in ranked.enumerated() {
            let found = entry.value.sorted().map { pages[$0] }
            var perDocument: [String: Int] = [:]
            for page in found { perDocument[page.document, default: 0] += 1 }
            let documents = perDocument.sorted {
                $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key
            }

            let number = String(rank + 1)
            lines.append("")
            lines.append(
                "\(String(repeating: " ", count: max(0, 2 - number.count)))\(number). \(entry.key)  -  "
                    + "\(found.count) pages in \(documents.count) document(s)")

            var parts = documents.prefix(maxDocumentsShown).map { name, count in
                let share = String(format: "%.0f%%", Double(count) * 100 / Double(found.count))
                return "\(name) \(count) (\(share))"
            }
            if documents.count > maxDocumentsShown {
                parts.append("+\(documents.count - maxDocumentsShown) more")
            }
            lines.append("      \(parts.joined(separator: ", "))")

            // One example so the topic can be sanity-checked: from the longest page with it.
            if let example = found.max(by: { $0.text.count < $1.text.count }),
                let position = example.nouns[entry.key]
            {
                let snippet = TextCleaner.snippet(
                    example.text, around: position, length: exampleLength)
                lines.append("      e.g. [\(example.document) p. \(example.page)] \"\(snippet)\"")
            }
        }
        return lines
    }
}
