import Foundation

enum TextCleaner {
    /// Tidies the raw text of a page: normalises line endings, drops NULs and soft hyphens,
    /// and rejoins words hyphenated across two lines.
    static func tidy(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{0}", with: "")
            .replacingOccurrences(
                of: #"(\p{L})[-\u00AD\u2010]\n[ \t]*(\p{Ll})"#, with: "$1$2",
                options: .regularExpression)
            .replacingOccurrences(of: "\u{AD}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One clean paragraph without links and addresses, for topic extraction.
    static func paragraph(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace)
            .filter { !$0.contains("://") && !$0.contains("www.") && !$0.contains("@") }
            .joined(separator: " ")
    }

    /// About `length` characters of `text` surrounding `index`.
    static func snippet(_ text: String, around index: String.Index, length: Int) -> String {
        let start = text.index(index, offsetBy: -(length / 3), limitedBy: text.startIndex)
            ?? text.startIndex
        let end = text.index(start, offsetBy: length, limitedBy: text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "…" : "")
            + String(text[start..<end])
            + (end < text.endIndex ? "…" : "")
    }
}
