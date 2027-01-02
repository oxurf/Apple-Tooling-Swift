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

    /// - Parameter partialNames: see `ConversationAnonymizer.anonymize`.
    public init(
        question: String, subjects: [AnalysisSubject] = [], provider: String, model: String,
        dryRun: Bool = false, partialNames: Bool = true
    ) {
        self.question = question
        self.subjects = subjects
        self.provider = provider
        self.model = model
        self.dryRun = dryRun
        self.partialNames = partialNames
    }

    /// Returns the text to print. Warnings go to stderr.
    public func output(for conversation: ConversationContext) throws -> String {
        try output(
            for: conversation, using: AnalysisProviderRegistry.make(provider: provider, model: model),
            warn: { FileHandle.standardError.write(Data(("warning: " + $0 + "\n").utf8)) })
    }

    func output(
        for conversation: ConversationContext, using llm: any ConversationAnalysisProvider,
        warn: (String) -> Void
    ) throws -> String {
        let anonymized = ConversationAnonymizer.anonymize(
            conversation, subjects: subjects, partialNames: partialNames)
        let masked = try anonymized.maskedQuestion(question)
        let sent = dryRun ? "would be sent" : "is sent"
        let unmapped = masked.unmappedNames()
        for name in unmapped {
            warn("'\(name)' in the question looks like a personal name and \(sent) as it is. Use --subject '\(name)' to mask it, or --keep '\(name)' to send it without this warning.")
        }
        for name in masked.lowercasedNames where !unmapped.contains(name) {
            warn("'\(name)' in the question is part of a known name but is lowercase, so it \(sent) as it is. Capitalise it if you mean the person.")
        }

        if dryRun { return dryRunReport(anonymized, question: masked) }
        let answer = try ConversationAnalyzer(provider: llm)
            .answer(question: masked.text, about: anonymized.context)
        return anonymized.restore(answer)
    }

    private func dryRunReport(_ anonymized: ConversationAnonymizer.Result, question: MaskedQuestion) -> String {
        let used = anonymized.used.union(question.used)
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
            ("Masked question", [question.text]),
            ("Masked transcript", [anonymized.context.transcript]),
        ]
        return sections.filter { !$0.lines.isEmpty }
            .map { "\($0.title):\n\($0.lines.joined(separator: "\n"))" }
            .joined(separator: "\n\n")
    }
}
