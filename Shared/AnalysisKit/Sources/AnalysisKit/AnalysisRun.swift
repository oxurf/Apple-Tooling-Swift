import Foundation

/// The part of every `analyse` command that follows loading: mask the conversation and the
/// question, then either show what would be sent or ask the provider and restore its answer.
public struct AnalysisRun {
    public let question: String
    public let subjects: [AnalysisSubject]
    public let provider: String
    public let model: String
    public let dryRun: Bool
    public let partialNames: Bool
    public let me: String?
    public let maxInputTokens: Int?
    public let chunking: Bool

    /// Used for a model whose limit is not known.
    static let assumedInputTokens = 50_000

    /// - Parameters:
    ///   - partialNames: see `ConversationAnonymizer.anonymize`.
    ///   - me: the sender label of the user's own messages, so that the model knows who "I" is.
    ///   - maxInputTokens: the most input per request; nil means the limit of the model.
    ///   - chunking: whether a conversation over that limit is split. If not, it is an error.
    public init(
        question: String, subjects: [AnalysisSubject] = [], provider: String, model: String,
        dryRun: Bool = false, partialNames: Bool = true, me: String? = nil,
        maxInputTokens: Int? = nil, chunking: Bool = true
    ) {
        self.question = question
        self.subjects = subjects
        self.provider = provider
        self.model = model
        self.dryRun = dryRun
        self.partialNames = partialNames
        self.me = me
        self.maxInputTokens = maxInputTokens
        self.chunking = chunking
    }

    /// Returns the text to print. Warnings and progress go to stderr.
    public func output(for conversation: ConversationContext) throws -> String {
        func log(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }
        return try output(
            for: conversation, using: AnalysisProviderRegistry.make(provider: provider, model: model),
            warn: { log("warning: " + $0) }, progress: log)
    }

    func output(
        for conversation: ConversationContext, using llm: any ConversationAnalysisProvider,
        warn: (String) -> Void, progress: @escaping (String) -> Void = { _ in }
    ) throws -> String {
        let anonymized = ConversationAnonymizer.anonymize(
            conversation, subjects: subjects, partialNames: partialNames)
        let masked = try anonymized.maskedQuestion(question)
        warnAboutNames(in: masked, place: "the question", warn: warn)
        let (notes, usedInNotes) = try notes(for: anonymized, question: masked, warn: warn)
        let context = anonymized.context.with(notes: notes)

        let limit = maxInputTokens ?? llm.maxInputTokens ?? Self.assumedInputTokens
        let limitText = describeLimit(limit, known: llm.maxInputTokens != nil)
        let analyzer = ConversationAnalyzer(provider: llm, maxInputTokens: limit, progress: progress)
        let plan = try analyzer.plan(question: masked.text, about: context)
        let size = "about \(Self.format(plan.inputTokens)) tokens"

        if dryRun {
            let used = anonymized.used.union(masked.used).union(usedInNotes)
            return dryRunReport(
                anonymized, context: context, question: masked.text, used: used,
                size: ["\(size); \(limitText)", describe(plan)])
        }
        if plan.parts.count > 1 {
            guard chunking else {
                throw AnalysisKitError.message(
                    "the selection does not fit in one request (\(size); \(limitText)) and --no-chunking is set. Narrow the selection, use a model with a larger limit, or remove --no-chunking.")
            }
            warn("the selection does not fit in one request (\(size); \(limitText)), so it is split into \(plan.parts.count) parts. The answer is based on evidence extracted from each part, not on the full text.")
        }
        return anonymized.restore(try analyzer.answer(question: masked.text, about: context, plan: plan))
    }

    private func describeLimit(_ limit: Int, known: Bool) -> String {
        let number = Self.format(limit)
        if maxInputTokens != nil { return "the limit set with --max-input-tokens is \(number)" }
        if known { return "the limit of \(model) is \(number)" }
        return "the limit of \(model) is not known, so \(number) is assumed; set it with --max-input-tokens"
    }

    private func describe(_ plan: ConversationAnalyzer.Plan) -> String {
        let count = plan.parts.count
        if count == 1 { return "Fits in one request." }
        if !chunking { return "Does not fit in one request, so --no-chunking would stop with an error." }
        return "Would be split into \(count) parts and take at least \(count + 1) requests."
    }

    private static func format(_ number: Int) -> String {
        number.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    private func warnAboutNames(in masked: MaskedQuestion, place: String, warn: (String) -> Void) {
        let sent = dryRun ? "would be sent" : "is sent"
        let unmapped = masked.unmappedNames()
        for name in unmapped {
            warn("'\(name)' in \(place) looks like a personal name and \(sent) as it is. Use --subject '\(name)' to mask it, or --keep '\(name)' to send it without this warning.")
        }
        for name in masked.lowercasedNames where !unmapped.contains(name) {
            warn("'\(name)' in \(place) is part of a known name but is lowercase, so it \(sent) as it is. Capitalise it if you mean the person.")
        }
    }

    /// Says which participant is the user, and the roles of the subjects that occur in the
    /// transcript or the question. Other roles stay here: a shared file lists unrelated people.
    private func notes(
        for anonymized: ConversationAnonymizer.Result, question: MaskedQuestion, warn: (String) -> Void
    ) throws -> (notes: [String], used: Set<String>) {
        var notes: [String] = []
        var used: Set<String> = []
        if let me, let pseudonym = anonymized.senders[me] {
            notes.append("\(pseudonym) is the user who is asking the question.")
        }
        let present = anonymized.used.union(question.used)
        for (subject, pseudonym) in anonymized.subjects where present.contains(pseudonym) {
            guard let role = subject.role else { continue }
            let place = "the role of '\(subject.name)'"
            // A note is one line.
            let masked = try anonymized.maskedQuestion(
                role.split(whereSeparator: \.isWhitespace).joined(separator: " "), in: place)
            warnAboutNames(in: masked, place: place, warn: warn)
            notes.append("\(pseudonym): \(masked.text)")
            used.formUnion(masked.used)
        }
        return (notes, used)
    }

    /// - Parameter used: every replacement in what would be sent, including the notes.
    private func dryRunReport(
        _ anonymized: ConversationAnonymizer.Result, context: ConversationContext, question: String,
        used: Set<String>, size: [String]
    ) -> String {
        let found = anonymized.subjects.filter { used.contains($0.pseudonym) }
        let missing = anonymized.subjects.filter { !used.contains($0.pseudonym) }
        let mapping = anonymized.mapping.filter { item in !missing.contains { $0.pseudonym == item.pseudonym } }
        let sections: [(title: String, lines: [String])] = [
            (
                "Mapping (real names; never sent)",
                mapping.map { "\($0.pseudonym) = \($0.originals.joined(separator: ", "))" }
            ),
            ("Sent in the clear", found.filter(\.subject.keep).map(\.subject.name)),
            (
                "Not found in this selection",
                missing.map { $0.subject.identifiers.joined(separator: ", ") }
            ),
            ("Size (estimated)", size),
            (ConversationContext.notesTitle, context.noteLines),
            ("Masked question", [question]),
            ("Masked transcript", [context.transcript]),
        ]
        return sections.filter { !$0.lines.isEmpty }
            .map { "\($0.title):\n\($0.lines.joined(separator: "\n"))" }
            .joined(separator: "\n\n")
    }
}
