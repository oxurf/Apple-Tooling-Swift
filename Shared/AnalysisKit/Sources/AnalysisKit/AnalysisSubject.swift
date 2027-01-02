import Foundation

/// A person or entity named by the user, with every identifier that should share one pseudonym.
public struct AnalysisSubject: Equatable {
    public enum Kind: String {
        case person, entity
    }

    public let name: String
    public let aliases: [String]
    public let kind: Kind
    /// What the subject is to the user, such as "my landlord". Sent, after masking.
    public let role: String?
    /// Whether `name` is sent in the clear. `aliases` are still replaced, by `name`.
    public private(set) var keep: Bool

    var identifiers: [String] { [name] + aliases }

    init(name: String, aliases: [String] = [], kind: Kind = .person, role: String? = nil, keep: Bool = false) throws {
        guard !Self.looksLikeAPseudonym(name) else {
            throw AnalysisKitError.message("'\(name)' cannot be a subject's name: it looks like a pseudonym.")
        }
        self.name = name
        self.aliases = aliases
        self.kind = kind
        self.role = role
        self.keep = keep
    }

    /// Parses `Name=alias,alias`. `Name` alone is accepted for someone with no other identifier.
    public init(parsing value: String) throws {
        let parts = value.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        func trimmed(_ text: Substring) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let name = trimmed(parts[0])
        let aliases = parts.count == 1 ? [] : parts[1].split(separator: ",").map(trimmed).filter { !$0.isEmpty }
        guard !name.isEmpty, parts.count == 1 || !aliases.isEmpty else {
            throw AnalysisKitError.message("invalid --subject '\(value)'; expected 'Name=alias,alias'.")
        }
        try self.init(name: name, aliases: aliases)
    }

    /// Parses every `--subject` value and rejects identifiers claimed by two subjects.
    public static func parse(_ values: [String]) throws -> [AnalysisSubject] {
        let subjects = try values.map(AnalysisSubject.init(parsing:))
        try checkConflicts(in: subjects)
        return subjects
    }

    /// Combines everything that decides what is masked in one run, in this order:
    /// - `file`: the entries of the subjects files.
    /// - `subjects`: `--subject` values. One with the name of a file entry adds its aliases to that
    ///   entry; any other shared identifier is an error.
    /// - `redact`: terms to mask. One that identifies a kept subject turns `keep` off.
    /// - `keep`: names to send in the clear.
    static func merge(
        file: [AnalysisSubject], subjects: [AnalysisSubject], redact: [String] = [], keep: [String] = []
    ) throws -> [AnalysisSubject] {
        var merged = file
        for subject in subjects {
            let key = LabelText.key(subject.name)
            if let index = merged.firstIndex(where: { LabelText.key($0.name) == key }) {
                merged[index] = try merged[index].adding(aliases: subject.aliases)
            } else {
                merged.append(subject)
            }
        }
        try checkConflicts(in: merged)

        let redact = try redact.map { try term($0, of: "--redact") }
        for term in redact {
            if let index = merged.firstIndex(where: { $0.isIdentified(by: term) }) {
                merged[index].keep = false
            } else {
                merged.append(try AnalysisSubject(name: term, kind: .entity))
            }
        }
        for name in try keep.map({ try term($0, of: "--keep") }) {
            let key = LabelText.key(name)
            if let index = merged.firstIndex(where: { LabelText.key($0.name) == key }) {
                merged[index].keep = true
            } else if let owner = merged.first(where: { $0.isIdentified(by: name) }) {
                // Keeping an alias would send the full name, which is more than was asked for.
                throw AnalysisKitError.message(
                    "--keep '\(name)' is another identifier of '\(owner.name)'. Use --keep '\(owner.name)' to send that name.")
            } else {
                merged.append(try AnalysisSubject(name: name, kind: .entity, keep: true))
            }
        }
        for term in redact {
            let expression = Masker.expression(for: [term])
            for subject in merged where subject.keep {
                let name = subject.name.precomposedStringWithCanonicalMapping
                let isInName = expression?.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
                if isInName || subject.isIdentified(by: term) {
                    throw AnalysisKitError.message(
                        "--redact '\(term)' cannot be used while '\(subject.name)' is sent in the clear.")
                }
            }
        }
        return merged
    }

    private static func term(_ value: String, of option: String) throws -> String {
        let term = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { throw AnalysisKitError.message("\(option) needs a value.") }
        guard LabelText.key(term) != "me" else {
            throw AnalysisKitError.message("\(option) '\(term)' has no effect: \"Me\" is never replaced in text.")
        }
        return term
    }

    static func checkConflicts(in subjects: [AnalysisSubject]) throws {
        for (index, subject) in subjects.enumerated() {
            for other in subjects[..<index] {
                if let shared = subject.identifiers.first(where: other.isIdentified(by:)) {
                    throw AnalysisKitError.message(
                        "subjects '\(other.name)' and '\(subject.name)' both claim '\(shared)'.")
                }
            }
        }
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

    private func adding(aliases more: [String]) throws -> AnalysisSubject {
        var known = Set(identifiers.map(LabelText.key))
        let new = more.filter { known.insert(LabelText.key($0)).inserted }
        return try AnalysisSubject(name: name, aliases: aliases + new, kind: kind, role: role, keep: keep)
    }

    /// A subject called "Person 1" could not be told apart from the pseudonym.
    private static func looksLikeAPseudonym(_ name: String) -> Bool {
        LabelText.key(name).range(
            of: #"^(?:person|entity|participant|conversation) \d+$"#, options: .regularExpression) != nil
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
