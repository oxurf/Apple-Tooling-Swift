import Foundation
import NaturalLanguage

/// Replaces direct identifiers before any provider receives the selected transcript.
public enum ConversationAnonymizer {
    public struct Result {
        /// The masked transcript.
        public let context: ConversationContext
        /// Every pseudonym with the identifiers it stands for. Kept subjects are not listed: their
        /// name is sent, so there is nothing to restore.
        public let mapping: [(pseudonym: String, originals: [String])]
        /// Every subject with what replaces its identifiers: a pseudonym, or its name if kept.
        let subjects: [(subject: AnalysisSubject, pseudonym: String)]
        /// What each sender label was replaced by.
        let senders: [String: String]
        /// The replacements that occur in the masked transcript.
        let used: Set<String>
        private let masker: Masker
        private let pseudonymExpression: NSRegularExpression?
        private let originals: [String: String]

        /// Masks a question with the transcript's mapping. Part of a name also resolves, when it
        /// is capitalised and fits one person only; otherwise this throws and lists the matches.
        public func mask(_ question: String) throws -> String {
            try maskedQuestion(question).text
        }

        /// Puts the original names back into an answer.
        public func restore(_ answer: String) -> String {
            Masker.substitute(in: [TextPiece(original: answer)], with: pseudonymExpression) {
                originals[LabelText.key($0)]
            }.map(\.masked).joined()
        }

        /// - Parameter place: where the text is, for error messages. Roles are masked like questions.
        func maskedQuestion(_ question: String, in place: String = "the question") throws -> MaskedQuestion {
            let (pieces, lowercased) = try masker.maskQuestion(question, in: place)
            return MaskedQuestion(pieces: pieces, lowercasedNames: lowercased)
        }

        fileprivate init(
            context: ConversationContext, mapping: [(pseudonym: String, originals: [String])],
            subjects: [(subject: AnalysisSubject, pseudonym: String)], senders: [String: String],
            used: Set<String>, masker: Masker
        ) {
            self.context = context
            self.mapping = mapping
            self.subjects = subjects
            self.senders = senders
            self.used = used
            self.masker = masker
            pseudonymExpression = Masker.expression(for: mapping.map(\.pseudonym))
            originals = Dictionary(
                mapping.map { (LabelText.key($0.pseudonym), $0.originals[0]) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// - Parameter partialNames: whether part of a sender label can stand for it in a question.
    ///   Turn it off when senders are not people. Subjects that are people always allow it.
    public static func anonymize(
        _ source: ConversationContext, subjects: [AnalysisSubject] = [], partialNames: Bool = true
    ) -> Result {
        let named = withPseudonyms(subjects)
        var conversations: [String: String] = [:]
        var participants: [String: String] = [:]
        var conversationMapping: [(pseudonym: String, originals: [String])] = []
        var participantMapping: [(pseudonym: String, originals: [String])] = []
        // People can be meant by part of their name. An entity cannot, or "Project" would stand for
        // "Project Falcon", unless it is a sender and so competes with the other senders' names.
        var people = named.filter { $0.subject.kind == .person }.flatMap { item in
            item.subject.identifiers.map { (label: $0, pseudonym: item.pseudonym, name: item.subject.name) }
        }
        for entry in source.entries {
            if conversations[entry.conversation] == nil {
                // The title of a one-to-one chat is a person's name, and stays "Conversation N".
                if let owner = named.first(where: {
                    ($0.subject.keep || $0.subject.kind == .entity) && $0.subject.isIdentified(by: entry.conversation)
                }) {
                    conversations[entry.conversation] = owner.pseudonym
                } else {
                    let pseudonym = "Conversation \(conversationMapping.count + 1)"
                    conversations[entry.conversation] = pseudonym
                    conversationMapping.append((pseudonym, [entry.conversation]))
                }
            }
            if participants[entry.sender] == nil {
                if let owner = named.first(where: { $0.subject.isIdentified(by: entry.sender) }) {
                    participants[entry.sender] = owner.pseudonym
                    if partialNames, owner.subject.kind == .entity {
                        people.append((entry.sender, owner.pseudonym, owner.subject.name))
                    }
                } else {
                    let pseudonym = "Participant \(participantMapping.count + 1)"
                    participants[entry.sender] = pseudonym
                    participantMapping.append((pseudonym, [entry.sender]))
                    if partialNames { people.append((entry.sender, pseudonym, entry.sender)) }
                }
            }
        }

        // The first owner of a label wins: in a one-to-one chat the title is also the sender, and
        // in message text that string means the person.
        let subjectLabels = named.flatMap { item in
            item.subject.identifiers.map { (label: $0, pseudonym: item.pseudonym) }
        }
        let otherLabels = (participantMapping + conversationMapping).flatMap { item in
            item.originals.map { (label: $0, pseudonym: item.pseudonym) }
        }
        let masker = Masker(labels: subjectLabels + otherLabels, people: people)
        var used = Set(conversations.values).union(participants.values)
        let entries = source.entries.map { entry in
            let pieces = masker.maskTranscript(entry.text)
            used.formUnion(pieces.compactMap(\.replacement))
            return ConversationEntry(
                timestamp: entry.timestamp,
                conversation: conversations[entry.conversation] ?? "Conversation",
                sender: participants[entry.sender] ?? "Participant",
                text: pieces.map(\.masked).joined())
        }
        let subjectMapping = named.filter { !$0.subject.keep }.map {
            (pseudonym: $0.pseudonym, originals: $0.subject.identifiers)
        }
        return Result(
            context: ConversationContext(
                sourceName: source.sourceName,
                conversationName: "selected conversation",
                entries: entries),
            mapping: subjectMapping + participantMapping + conversationMapping,
            subjects: named, senders: participants, used: used, masker: masker)
    }

    /// Numbers people and entities separately. A kept subject goes by its own name and uses no number.
    private static func withPseudonyms(
        _ subjects: [AnalysisSubject]
    ) -> [(subject: AnalysisSubject, pseudonym: String)] {
        var people = 0
        var entities = 0
        return subjects.map { subject in
            if subject.keep { return (subject, subject.name) }
            switch subject.kind {
            case .person:
                people += 1
                return (subject, "Person \(people)")
            case .entity:
                entities += 1
                return (subject, "Entity \(entities)")
            }
        }
    }
}

/// A stretch of text, with its replacement once something has masked it.
struct TextPiece {
    let original: String
    var replacement: String?
    var masked: String { replacement ?? original }
}

struct MaskedQuestion {
    let pieces: [TextPiece]
    /// Lowercase words that are also part of a known name. They are not masked, because they
    /// are often ordinary words ("will", "rose").
    let lowercasedNames: [String]

    var text: String { pieces.map(\.masked).joined() }

    /// The replacements that occur in the question.
    var used: Set<String> { Set(pieces.compactMap(\.replacement)) }

    /// Personal names recognised on-device that no pseudonym covers. Best-effort: the recogniser
    /// misses many names, especially lowercase ones.
    func unmappedNames() -> [String] {
        // Tag the original wording, which reads more naturally than the masked one.
        let question = pieces.map(\.original).joined()
        var uncovered: [Range<String.Index>] = []
        var offset = 0
        for piece in pieces {
            let end = offset + piece.original.utf16.count
            if piece.replacement == nil {
                uncovered.append(
                    String.Index(utf16Offset: offset, in: question)..<String.Index(utf16Offset: end, in: question))
            }
            offset = end
        }

        var names: [String] = []
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = question
        tagger.enumerateTags(
            in: question.startIndex..<question.endIndex, unit: .word, scheme: .nameType,
            options: [.omitPunctuation, .omitWhitespace, .joinNames]
        ) { tag, range in
            guard tag == .personalName else { return true }
            for part in uncovered where part.overlaps(range) {
                let name = question[part.clamped(to: range)]
                    .trimmingCharacters(in: CharacterSet.letters.inverted)
                if !name.isEmpty && !names.contains(name) { names.append(name) }
            }
            return true
        }
        return names
    }
}

/// Applies one label-to-pseudonym mapping. Masked pieces are never scanned again, so the digits
/// of "Person 1" cannot be taken for the start of a phone number.
struct Masker {
    private struct Partial {
        var people: [(pseudonym: String, name: String)] = []
    }

    private let pseudonyms: [String: String]
    private let phones: [(number: PhoneNumber, pseudonym: String)]
    private let addressExpression: NSRegularExpression?
    private let nameExpression: NSRegularExpression?
    private let partials: [String: Partial]
    private let partialExpression: NSRegularExpression?

    init(labels: [(label: String, pseudonym: String)], people: [(label: String, pseudonym: String, name: String)]) {
        var pseudonyms: [String: String] = [:]
        var phones: [(number: PhoneNumber, pseudonym: String)] = []
        var addresses: [String] = []
        var names: [String] = []
        for (label, pseudonym) in labels where Self.shouldReplaceInText(label) {
            let key = LabelText.key(label)
            guard pseudonyms[key] == nil else { continue }
            pseudonyms[key] = pseudonym
            if let number = PhoneNumber(label) {
                phones.append((number, pseudonym))
            } else if Self.isAddress(label) {
                addresses.append(label)
            } else {
                names.append(label)
            }
        }

        var partials: [String: Partial] = [:]
        var partialLabels: [String] = []
        for person in people where Self.shouldReplaceInText(person.label) {
            guard PhoneNumber(person.label) == nil, !Self.isAddress(person.label) else { continue }
            for partial in Self.partialNames(of: person.label) {
                let key = LabelText.key(partial)
                if partials[key] == nil { partialLabels.append(partial) }
                if partials[key]?.people.contains(where: { $0.pseudonym == person.pseudonym }) != true {
                    partials[key, default: Partial()].people.append((person.pseudonym, person.name))
                }
            }
        }

        self.pseudonyms = pseudonyms
        self.phones = phones
        self.partials = partials
        addressExpression = Self.expression(
            for: addresses, before: #"(?<![\p{L}\p{N}._%+-])"#, after: #"(?![\p{L}\p{N}-]|\.[\p{L}\p{N}])"#)
        nameExpression = Self.expression(for: names)
        partialExpression = Self.expression(for: partialLabels)
    }

    func maskTranscript(_ text: String) -> [TextPiece] {
        redactPhones(in: maskLabels(in: text))
    }

    func maskQuestion(_ question: String, in place: String) throws -> (pieces: [TextPiece], lowercased: [String]) {
        var lowercased: [String] = []
        var ambiguity: AnalysisKitError?
        let pieces = Self.substitute(in: maskLabels(in: question), with: partialExpression) { match in
            guard let people = partials[LabelText.key(match)]?.people else { return nil }
            if match.first?.isLowercase == true {
                if !lowercased.contains(match) { lowercased.append(match) }
                return nil
            }
            if people.count > 1, ambiguity == nil {
                let matches = people.map { "  - \($0.name)" }.joined(separator: "\n")
                ambiguity = .message(
                    "'\(match)' in \(place) matches several people:\n\(matches)\nUse a full name.")
            }
            return people[0].pseudonym
        }
        if let ambiguity { throw ambiguity }
        return (redactPhones(in: pieces), lowercased)
    }

    /// Known addresses and numbers go before the generic patterns, which would hide whose they
    /// are. Names go after them, so that a name never matches inside an email address.
    private func maskLabels(in text: String) -> [TextPiece] {
        var pieces = [TextPiece(original: text.precomposedStringWithCanonicalMapping)]
        pieces = Self.substitute(in: pieces, with: addressExpression) { pseudonyms[LabelText.key($0)] ?? "<EMAIL>" }
        if !phones.isEmpty { pieces = Self.substitute(in: pieces, finding: knownPhones) }
        pieces = Self.substitute(in: pieces, with: Self.emailExpression) { _ in "<EMAIL>" }
        pieces = Self.substitute(in: pieces, with: Self.urlExpression) { _ in "<URL>" }
        return Self.substitute(in: pieces, with: nameExpression) { pseudonyms[LabelText.key($0)] ?? "<NAME>" }
    }

    // MARK: - Labels

    private static func shouldReplaceInText(_ label: String) -> Bool {
        // "Me" is a generic role label and replacing it in prose would erase ordinary pronouns.
        let key = LabelText.key(label)
        return !key.isEmpty && key != "me"
    }

    private static func isAddress(_ label: String) -> Bool {
        label.contains("@") || label.contains("://")
    }

    /// Every run of consecutive words in a name. Runs made only of particles ("de", "van"),
    /// initials or numbers are left out.
    private static func partialNames(of label: String) -> [String] {
        let words = label.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet.alphanumerics.inverted) }
            .filter { !$0.isEmpty }
        let hasCapitals = words.contains { $0.first?.isUppercase == true }
        func isDistinctive(_ word: String) -> Bool {
            guard word.count > 1, let first = word.first, first.isLetter else { return false }
            return !hasCapitals || !first.isLowercase
        }
        return words.indices.flatMap { start in
            (start..<words.count).compactMap { end in
                let run = words[start...end]
                return run.contains(where: isDistinctive) ? run.joined(separator: " ") : nil
            }
        }
    }

    // MARK: - Substitution

    /// Matches any of the labels as whole words, preferring the longest.
    static func expression(
        for labels: [String], before: String = #"(?<![\p{L}\p{N}])"#, after: String = #"(?![\p{L}\p{N}])"#
    ) -> NSRegularExpression? {
        guard !labels.isEmpty else { return nil }
        let alternatives = labels.sorted { $0.count > $1.count }.map { label in
            label.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace)
                .map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: #"\s+"#)
        }
        return try? NSRegularExpression(
            pattern: "\(before)(?:\(alternatives.joined(separator: "|")))\(after)", options: .caseInsensitive)
    }

    static func substitute(
        in pieces: [TextPiece], with expression: NSRegularExpression?, replacement: (String) -> String?
    ) -> [TextPiece] {
        guard let expression else { return pieces }
        return substitute(in: pieces) { text in
            ranges(of: expression, in: text, within: text.startIndex..<text.endIndex).compactMap { range in
                replacement(String(text[range])).map { (range, $0) }
            }
        }
    }

    /// `finding` returns ordered, non-overlapping ranges with their replacements.
    private static func substitute(
        in pieces: [TextPiece], finding: (String) -> [(Range<String.Index>, String)]
    ) -> [TextPiece] {
        pieces.flatMap { piece -> [TextPiece] in
            guard piece.replacement == nil else { return [piece] }
            let text = piece.original
            var result: [TextPiece] = []
            var cursor = text.startIndex
            for (range, replacement) in finding(text) {
                if range.lowerBound > cursor {
                    result.append(TextPiece(original: String(text[cursor..<range.lowerBound])))
                }
                result.append(TextPiece(original: String(text[range]), replacement: replacement))
                cursor = range.upperBound
            }
            if cursor < text.endIndex { result.append(TextPiece(original: String(text[cursor...]))) }
            return result
        }
    }

    private static func ranges(
        of expression: NSRegularExpression, in text: String, within range: Range<String.Index>
    ) -> [Range<String.Index>] {
        expression.matches(in: text, range: NSRange(range, in: text)).compactMap { Range($0.range, in: text) }
    }

    private static func compiled(_ pattern: String) -> NSRegularExpression {
        // The patterns are constants, covered by tests.
        try! NSRegularExpression(pattern: pattern)
    }

    private static let emailExpression = compiled(
        #"(?i)(?<![\p{L}\p{N}._%+-])[\p{L}\p{N}._%+-]+@[\p{L}\p{N}.-]+\.[A-Za-z]{2,}(?![\p{L}\p{N}-]|\.[\p{L}\p{N}])"#)
    private static let urlExpression = compiled(#"(?i)\b(?:https?://|www\.)[^\s<>]+"#)

    // MARK: - Phone numbers

    private static let phoneExpression = compiled(#"(?<!\w)\+?\d(?:[\d(). -]{5,}\d)(?!\w)"#)
    private static let internationalPhoneExpression = compiled(#"(?<!\w)\+\d(?:[\d(). -]{5,}\d)(?!\w)"#)
    private static let digitGroupExpression = compiled(#"\+?\d+"#)

    /// Dates, year ranges and amounts, which `phoneExpression` would otherwise swallow.
    private static let notPhoneExpressions: [NSRegularExpression] = {
        let year = #"(?:19|20)\d\d"#
        let month = #"(?:0?[1-9]|1[0-2])"#
        let day = #"(?:0?[1-9]|[12]\d|3[01])"#
        let currency = #"(?:[€\$£¥]|EUR|USD|GBP|CHF|JPY)"#
        let gap = #"[ \u00A0]?"#
        let number = #"(?:\d{1,3}(?:[ .]\d{3})+|\d+)(?:[.,]\d{1,2})?"#
        let patterns = [
            // 2026-03-31, 2026.03.31
            #"(?<![\d.-])\#(year)([-.])\#(month)\1\#(day)(?!\d|[.-]\d)"#,
            // 31-03-2026, 31.03.2026, 03-31-2026
            #"(?<![\d.-])\#(day)([-.])\#(day)\1\#(year)(?!\d|[.-]\d)"#,
            // 2024 - 2027, 2023 2024 2025
            #"(?<![\d.+-])(?<!\d )\#(year)(?:(?: ?- ?| )\#(year))+(?!\d|[ .-]\d)"#,
            // 1.250.000, 125.000 and 1.250,50, but not the phone number 600.111.222
            #"(?<![\d.+-])(?:\d{1,2}(?:\.\d{3})+|\d{3}\.\d{3})(?:,\d{1,2})?(?!\d|\.\d)"#,
            // 1250000.00
            #"(?<![\d.+-])\d+\.\d{2}(?!\d|\.\d)"#,
            // 1 250 000,00
            #"(?<![\d.+-])(?<!\d )\d{1,3}(?: \d{3})+,\d{2}(?!\d)"#,
            // EUR 1 250 000
            #"(?<=\#(currency)\#(gap))\#(number)(?!\d)"#,
            // 1 250 000 EUR
            #"(?<![\d.+-])(?<!\d )\#(number)(?=\#(gap)\#(currency))"#,
        ]
        return patterns.map(compiled)
    }()

    /// Numbers that belong to a label, however they are punctuated. A candidate can run into a
    /// neighbouring date or number, so every run of its digit groups is tried, longest first.
    private func knownPhones(in text: String) -> [(Range<String.Index>, String)] {
        var found: [(Range<String.Index>, String)] = []
        for candidate in Self.ranges(of: Self.phoneExpression, in: text, within: text.startIndex..<text.endIndex) {
            let groups = Self.ranges(of: Self.digitGroupExpression, in: text, within: candidate)
            var start = 0
            while start < groups.count {
                var next = start + 1
                // A phone number has at most 15 digits, and so at most 15 groups.
                for end in (start..<min(groups.count, start + 15)).reversed() {
                    let range = groups[start].lowerBound..<groups[end].upperBound
                    if let number = PhoneNumber(String(text[range])), let pseudonym = owner(of: number, isOneGroup: start == end)
                    {
                        found.append((range, pseudonym))
                        next = end + 1
                        break
                    }
                }
                start = next
            }
        }
        return found
    }

    private func owner(of number: PhoneNumber, isOneGroup: Bool) -> String? {
        if let exact = phones.first(where: { $0.number.isIdentical(to: number) }) { return exact.pseudonym }
        // In "31 333 123 4567" the 31 may be the end of a date, so leave it out of the match.
        let matches = Set(phones.filter {
            $0.number.matches(number) && (isOneGroup || !number.hasUnmarkedPrefix(over: $0.number))
        }.map(\.pseudonym))
        return matches.count == 1 ? matches.first : nil
    }

    private func redactPhones(in pieces: [TextPiece]) -> [TextPiece] {
        // A leading "+" means a phone number, whatever the digits after it look like.
        let pieces = Self.substitute(in: pieces, with: Self.internationalPhoneExpression) { _ in "<PHONE>" }
        return Self.substitute(in: pieces) { text in
            let whole = text.startIndex..<text.endIndex
            let kept = Self.notPhoneExpressions
                .flatMap { Self.ranges(of: $0, in: text, within: whole) }
                .sorted { $0.lowerBound < $1.lowerBound }

            // Look for other phone numbers only between the dates and amounts.
            var found: [Range<String.Index>] = []
            var cursor = text.startIndex
            for range in kept where range.upperBound > cursor {
                if range.lowerBound > cursor {
                    found += Self.ranges(of: Self.phoneExpression, in: text, within: cursor..<range.lowerBound)
                }
                cursor = range.upperBound
            }
            found += Self.ranges(of: Self.phoneExpression, in: text, within: cursor..<text.endIndex)
            return found.map { ($0, "<PHONE>") }
        }
    }
}
