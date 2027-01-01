import Foundation

/// A person named by the user, with every identifier that should share one pseudonym.
public struct AnalysisSubject: Equatable {
    public let name: String
    public let aliases: [String]

    var identifiers: [String] { [name] + aliases }

    /// Parses `Name=alias,alias`. `Name` alone is accepted for someone with no other identifier.
    public init(parsing value: String) throws {
        let parts = value.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        func trimmed(_ text: Substring) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        name = trimmed(parts[0])
        aliases = parts.count == 1 ? [] : parts[1].split(separator: ",").map(trimmed).filter { !$0.isEmpty }
        guard !name.isEmpty, parts.count == 1 || !aliases.isEmpty else {
            throw AnalysisKitError.message("invalid --subject '\(value)'; expected 'Name=alias,alias'.")
        }
    }

    /// Parses every `--subject` value and rejects identifiers claimed by two subjects.
    public static func parse(_ values: [String]) throws -> [AnalysisSubject] {
        let subjects = try values.map(AnalysisSubject.init(parsing:))
        for (index, subject) in subjects.enumerated() {
            for other in subjects[..<index] {
                if let shared = subject.identifiers.first(where: other.isIdentified(by:)) {
                    throw AnalysisKitError.message(
                        "--subject '\(subject.name)' and --subject '\(other.name)' both claim '\(shared)'.")
                }
            }
        }
        return subjects
    }

    func isIdentified(by label: String) -> Bool {
        let key = LabelText.key(label)
        let phone = PhoneNumber(label)
        return identifiers.contains { identifier in
            if LabelText.key(identifier) == key { return true }
            guard let phone, let own = PhoneNumber(identifier) else { return false }
            return own.matches(phone)
        }
    }
}

enum LabelText {
    /// Comparison key that ignores case, Unicode composition and the amount of whitespace.
    static func key(_ label: String) -> String {
        label.precomposedStringWithCanonicalMapping
            .folding(options: .caseInsensitive, locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
