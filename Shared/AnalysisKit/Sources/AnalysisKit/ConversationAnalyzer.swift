import Foundation

/// Runs a question against a conversation. Sends it whole if it fits in one request. Otherwise
/// splits it, extracts the evidence for the question from each part and answers from that evidence.
public struct ConversationAnalyzer {
    public static let minimumInputTokens = 4_000

    /// How a conversation would be sent.
    struct Plan {
        /// Estimated size of the whole conversation in one request.
        let inputTokens: Int
        /// The conversation in order. A single part is answered directly.
        let parts: [[ConversationEntry]]
    }

    /// Room for the fixed text of a prompt, which belongs to the provider.
    private static let promptTokens = 600
    /// More evidence than this per part is rarely useful and slow to write.
    private static let maxEvidenceTokens = 6_000
    private static let noEvidence = "NO RELEVANT EVIDENCE"

    public let provider: any ConversationAnalysisProvider
    public let maxInputTokens: Int
    private let progress: (String) -> Void

    /// - Parameter progress: receives a line before each request of a split conversation.
    public init(
        provider: any ConversationAnalysisProvider, maxInputTokens: Int, progress: @escaping (String) -> Void = { _ in }
    ) {
        self.provider = provider
        self.maxInputTokens = maxInputTokens
        self.progress = progress
    }

    public func answer(question: String, about conversation: ConversationContext) throws -> String {
        try answer(question: question, about: conversation, plan: plan(question: question, about: conversation))
    }

    func plan(question: String, about conversation: ConversationContext) throws -> Plan {
        guard maxInputTokens >= Self.minimumInputTokens else {
            throw AnalysisKitError.message("the input limit must be at least \(Self.minimumInputTokens) tokens.")
        }
        let total = inputTokens(question: question, context: conversation)
        if total <= maxInputTokens { return Plan(inputTokens: total, parts: [conversation.entries]) }
        // The numbers in the real instruction differ, by less than the margin in `promptTokens`.
        let instruction = extraction(question: question, part: 1, of: 1, words: 1_000)
        return Plan(inputTokens: total, parts: try split(conversation, for: instruction))
    }

    func answer(question: String, about conversation: ConversationContext, plan: Plan) throws -> String {
        guard plan.parts.count > 1 else { return try provider.answer(question: question, about: conversation) }

        let count = plan.parts.count
        let words = try evidenceWords(question: question, context: conversation, parts: count)
        var evidence: [ConversationEntry] = []
        for (index, part) in plan.parts.enumerated() {
            progress("Extracting evidence from part \(index + 1) of \(count)…")
            let notes = try provider.answer(
                question: extraction(question: question, part: index + 1, of: count, words: words),
                about: conversation.with(entries: part, stage: .extract))
            if !isEmptyEvidence(notes) {
                evidence.append(evidenceEntry(notes, label: "Part \(index + 1) of \(count)"))
            }
        }
        if evidence.isEmpty {
            evidence = [evidenceEntry("No part of the transcript contains relevant evidence.", label: "All parts")]
        }
        evidence = try condense(evidence, question: question, context: conversation)

        progress("Answering from the extracted evidence…")
        return try provider.answer(
            question: question, about: conversation.with(entries: evidence, stage: .answerFromEvidence))
    }

    /// Shortens the evidence only if it does not fit in the final request.
    private func condense(
        _ original: [ConversationEntry], question: String, context: ConversationContext
    ) throws -> [ConversationEntry] {
        var evidence = original
        while true {
            let combined = context.with(entries: evidence, stage: .condense)
            let size = inputTokens(question: question, context: combined)
            if size <= maxInputTokens { return evidence }

            let groups = try split(combined, for: condensing(question: question, words: 1_000))
            let words = try evidenceWords(question: question, context: context, parts: groups.count)
            var next: [ConversationEntry] = []
            for (index, group) in groups.enumerated() {
                progress("Condensing evidence, group \(index + 1) of \(groups.count)…")
                let notes = try provider.answer(
                    question: condensing(question: question, words: words),
                    about: context.with(entries: group, stage: .condense))
                next.append(evidenceEntry(notes, label: "Condensed group \(index + 1) of \(groups.count)"))
            }
            guard inputTokens(question: question, context: context.with(entries: next, stage: .condense)) < size else {
                throw AnalysisKitError.message(
                    "could not condense the extracted evidence below the input limit. Narrow the selection, or use a model with a larger limit.")
            }
            evidence = next
        }
    }

    // MARK: - Instructions

    private func extraction(question: String, part: Int, of count: Int, words: Int) -> String {
        """
        This is part \(part) of \(count) of a longer transcript. Do not answer the question at the end yet. Extract from this part all the evidence that could help to answer it; the answer will be written later from your notes alone, without the transcript.
        - Write one bullet per item, with its date or page, the conversation or document if there are several, who said it, and the fact.
        - Quote the decisive words verbatim, in the original language, for decisions, commitments, amounts, deadlines, refusals and disputed points. Keep each quote short.
        - Cover the whole part, not only what is most prominent. If the question is about topics, frequency, patterns or a complete list, include minor and recurring items too, and say how often and when each occurs.
        - Include evidence that contradicts other evidence. Keep separate events separate. Do not interpret or invent.
        - Copy labels such as "Participant 1" or "<EMAIL>" exactly.
        - Use at most \(words) words, and fewer if there is less to report.
        - If nothing is relevant, reply only: \(Self.noEvidence)

        The question is: \(question)
        """
    }

    private func condensing(question: String, words: Int) -> String {
        """
        Condense this evidence, which will be used to answer the question at the end. Do not answer it yet.
        - Remove repetition and the least relevant details first. Add up counts of the same thing.
        - Keep dates, pages, speakers, amounts, decisions, commitments, contradictions and the most important verbatim quotes.
        - Copy labels such as "Participant 1" or "<EMAIL>" exactly. Do not interpret or invent.
        - Use at most \(words) words.

        The question is: \(question)
        """
    }

    /// The length to ask for so that the evidence of all parts fits in the final request.
    private func evidenceWords(question: String, context: ConversationContext, parts: Int) throws -> Int {
        let tokens = min(Self.maxEvidenceTokens, try room(question: question, context: context) / parts)
        // Fewer words than tokens: Italian takes about 1.5 tokens per word.
        return max(100, tokens * 6 / 10)
    }

    private func isEmptyEvidence(_ notes: String) -> Bool {
        notes.count < Self.noEvidence.count + 10 && notes.uppercased().contains(Self.noEvidence)
    }

    private func evidenceEntry(_ notes: String, label: String) -> ConversationEntry {
        ConversationEntry(timestamp: nil, conversation: "Evidence", sender: label, text: "\n" + notes)
    }

    // MARK: - Splitting

    /// Where a conversation may be split, best first.
    private enum Boundary {
        case conversation, day, entry

        func separates(_ a: ConversationEntry, _ b: ConversationEntry) -> Bool {
            switch self {
            case .conversation: return a.conversation != b.conversation
            // The date, in "2026-03-01 09:30:00".
            case .day: return a.timestamp?.split(separator: " ").first != b.timestamp?.split(separator: " ").first
            case .entry: return true
            }
        }

        var next: Boundary? {
            switch self {
            case .conversation: return .day
            case .day: return .entry
            case .entry: return nil
            }
        }
    }

    /// Fills parts in order. Keeps a conversation in one part if it fits in one, else a day, else an
    /// entry; only an entry that is too large on its own is cut, between words.
    private func split(_ context: ConversationContext, for question: String) throws -> [[ConversationEntry]] {
        let available = try room(question: question, context: context)
        var parts: [[ConversationEntry]] = []
        var current: [ConversationEntry] = []
        var used = 0

        func add(_ block: [(entry: ConversationEntry, tokens: Int)], splittingAt boundary: Boundary?) throws {
            let size = block.reduce(0) { $0 + $1.tokens }
            if size > available {
                guard let boundary else {
                    for fragment in try block.flatMap({ try fragments(of: $0.entry, maxTokens: available) }) {
                        try add([(fragment, tokens(in: fragment))], splittingAt: nil)
                    }
                    return
                }
                var start = 0
                for index in 1...block.count
                where index == block.count || boundary.separates(block[index - 1].entry, block[index].entry) {
                    try add(Array(block[start..<index]), splittingAt: boundary.next)
                    start = index
                }
                return
            }
            if used + size > available {
                parts.append(current)
                current = []
                used = 0
            }
            current += block.map(\.entry)
            used += size
        }

        try add(context.entries.map { ($0, tokens(in: $0)) }, splittingAt: .conversation)
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    private func fragments(of entry: ConversationEntry, maxTokens: Int) throws -> [ConversationEntry] {
        func copy(_ text: String) -> ConversationEntry {
            ConversationEntry(
                timestamp: entry.timestamp, conversation: entry.conversation, sender: entry.sender, text: text)
        }
        // A few tokens of margin, as estimates of pieces do not add up exactly.
        let room = maxTokens - tokens(in: copy("")) - 8
        guard room > 100 else {
            throw AnalysisKitError.message("conversation labels are too long for the input limit.")
        }

        var result: [ConversationEntry] = []
        var current = ""
        var used = 0
        func append(_ piece: String) {
            let size = max(1, provider.estimatedTokens(in: piece))
            if used + size > room, !current.isEmpty {
                result.append(copy(current))
                current = ""
                used = 0
            }
            current += piece
            used += size
        }
        func appendWord(_ word: String) {
            if provider.estimatedTokens(in: word) > room { word.forEach { append(String($0)) } } else { append(word) }
        }

        var word = ""
        for character in entry.text {
            word.append(character)
            if character.isWhitespace {
                appendWord(word)
                word = ""
            }
        }
        if !word.isEmpty { appendWord(word) }
        if !current.isEmpty { result.append(copy(current)) }
        return result
    }

    // MARK: - Sizes

    /// The tokens left for entries in a request.
    private func room(question: String, context: ConversationContext) throws -> Int {
        let room = maxInputTokens - inputTokens(question: question, context: context.with(entries: []))
        guard room >= 1_000 else {
            throw AnalysisKitError.message(
                "the question and notes leave too little space for the conversation within the input limit of \(maxInputTokens) tokens.")
        }
        return room
    }

    private func inputTokens(question: String, context: ConversationContext) -> Int {
        Self.promptTokens + provider.estimatedTokens(in: question) + provider.estimatedTokens(in: context.sourceName)
            + provider.estimatedTokens(in: context.conversationName)
            + provider.estimatedTokens(in: context.notesBlock ?? "")
            + context.entries.reduce(0) { $0 + tokens(in: $1) }
    }

    /// Includes the line break after the entry.
    private func tokens(in entry: ConversationEntry) -> Int { provider.estimatedTokens(in: entry.line) + 1 }
}
