import Foundation

/// Reduces an email body to the text its sender newly wrote, so that quoted history is not
/// counted again in every reply. Best-effort: mail clients quote in many different ways.
enum QuoteStripper {
    /// Replaces HTML `<blockquote>` elements with a ">" line, which `newText` then recognises.
    static func markBlockquotes(_ html: String) -> String {
        var text = html
        // Innermost first, until no blockquote is left.
        let innermost = #"(?is)<blockquote\b[^>]*>(?:(?!<blockquote\b).)*?</blockquote>"#
        while let range = text.range(of: innermost, options: .regularExpression) {
            text.replaceSubrange(range, with: "<br>&gt; <br>")
        }
        return text
    }

    static func newText(_ body: String) -> String {
        let lines = body.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        var kept: [String] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            // Signature delimiter, or the start of unmarked history: nothing new follows.
            if line == "--" || isHistoryMarker(line) || isHeaderBlock(lines, at: index) { break }

            if let length = attributionLength(lines, at: index) {
                let next = lines[(index + length)...].first { !$0.isEmpty }
                // ">" quotes can have replies between them, so keep reading.
                if next?.hasPrefix(">") == true {
                    index += length
                    continue
                }
                break
            }

            if !line.hasPrefix(">") && !matches(line, #"^(Sent from my |Inviato da |Get Outlook for )"#) {
                kept.append(line)
            }
            index += 1
        }
        return kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func isHistoryMarker(_ line: String) -> Bool {
        matches(line, #"^-{2,}\s*(Original Message|Forwarded message|Messaggio originale|Messaggio inoltrato)\s*-{2,}"#)
            || matches(line, #"^(Begin forwarded message|Inizio messaggio inoltrato)\s*:"#)
    }

    /// Outlook style: "From: …" followed closely by "Sent: …" or "Date: …".
    private static func isHeaderBlock(_ lines: [String], at index: Int) -> Bool {
        guard matches(lines[index], #"^\*?(From|Da|De|Von)\s*:"#) else { return false }
        return lines.dropFirst(index + 1).prefix(4).contains {
            matches($0, #"^\*?(Sent|Date|Inviato|Data|Envoyé|Enviado|Fecha|Gesendet|Datum)\s*:"#)
        }
    }

    /// Number of lines of an "On <date>, <name> wrote:" attribution starting here (it may wrap).
    private static func attributionLength(_ lines: [String], at index: Int) -> Int? {
        guard matches(lines[index], #"^(On|Il|Le|El|Am)\s"#) else { return nil }
        var joined = ""
        for length in 1...3 {
            let position = index + length - 1
            guard position < lines.count, !lines[position].isEmpty else { return nil }
            joined += (joined.isEmpty ? "" : " ") + lines[position]
            if matches(joined, #"\d.*(wrote|ha scritto|a écrit|escribió|schrieb\b.*?)\s*:$"#) {
                return length
            }
        }
        return nil
    }
}
