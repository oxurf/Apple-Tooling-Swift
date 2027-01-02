import CLIKit
import Foundation

/// Resolves user-facing mailbox names or paths to the exact Mail URLs stored in the database.
enum MailboxSelection {
    private struct Mailbox {
        let url: String
        let components: [String]

        var path: String { components.joined(separator: "/") }
        var leaf: String { components.last ?? url }

        init(url: String) {
            self.url = url
            if let parsed = URLComponents(string: url) {
                self.components = parsed.percentEncodedPath
                    .split(separator: "/")
                    .map { String($0).removingPercentEncoding ?? String($0) }
                    .filter { !$0.isEmpty }
            } else {
                self.components = [url]
            }
        }
    }

    /// A repeated option selects the union of the named mailboxes. A mailbox filed in more than
    /// one selected folder remains one message, with only those matching copies retained.
    static func resolve(_ requested: [String], available: [String]) throws -> [String] {
        let mailboxes = Dictionary(
            uniqueKeysWithValues: Set(available.filter { !$0.isEmpty })
                .sorted()
                .map { ($0, Mailbox(url: $0)) })
        var selected = Set<String>()

        for rawRequest in requested {
            let request = rawRequest.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !request.isEmpty else { throw ToolError.message("--mailbox needs a non-empty value.") }

            let exact = mailboxes.values.filter { matchesExactly(request, mailbox: $0) }
            let candidates = exact.isEmpty
                ? mailboxes.values.filter { matchesPartially(request, mailbox: $0) }
                : exact
            guard !candidates.isEmpty else {
                throw ToolError.message("No mailbox matches '\(request)'. Use a mailbox name or path from Mail.")
            }
            guard candidates.count == 1, let match = candidates.first else {
                let matches = candidates.sorted { fold($0.path) < fold($1.path) }
                    .prefix(10).map { "  - \($0.path) [\($0.url)]" }
                    .joined(separator: "\n")
                throw ToolError.message(
                    "'\(request)' matches multiple mailboxes:\n\(matches)\nUse a longer mailbox path or the full mailbox URL.")
            }
            selected.insert(match.url)
        }
        return selected.sorted()
    }

    static func displayName(for url: String) -> String {
        let mailbox = Mailbox(url: url)
        return mailbox.path.isEmpty ? url : mailbox.path
    }

    private static func matchesExactly(_ request: String, mailbox: Mailbox) -> Bool {
        if fold(mailbox.url) == fold(request) { return true }
        let requestedPath = pathComponents(request)
        guard !requestedPath.isEmpty else { return fold(mailbox.leaf) == fold(request) }
        if requestedPath.count == 1 {
            return mailbox.components.contains { fold($0) == requestedPath[0] }
        }
        return mailbox.components.count >= requestedPath.count
            && Array(mailbox.components.suffix(requestedPath.count)).map(fold) == requestedPath
    }

    private static func matchesPartially(_ request: String, mailbox: Mailbox) -> Bool {
        let needle = fold(request)
        return fold(mailbox.url).contains(needle)
            || fold(mailbox.path).contains(needle)
            || mailbox.components.contains { fold($0).contains(needle) }
    }

    private static func pathComponents(_ value: String) -> [String] {
        value.split(separator: "/")
            .map { fold(String($0).removingPercentEncoding ?? String($0)) }
            .filter { !$0.isEmpty }
    }

    private static func fold(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
