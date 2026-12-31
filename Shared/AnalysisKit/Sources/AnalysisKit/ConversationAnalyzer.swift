import Foundation

/// Runs a question against a conversation, splitting oversized inputs into bounded requests and
/// combining question-focused summaries before producing the final answer.
public struct ConversationAnalyzer {
    public let provider: any ConversationAnalysisProvider
    public let maxInputBytes: Int

    public init(provider: any ConversationAnalysisProvider, maxInputBytes: Int = 200_000) {
        self.provider = provider
        self.maxInputBytes = maxInputBytes
    }

    public func answer(question: String, about conversation: ConversationContext) throws -> String {
        guard maxInputBytes > 8_000 else {
            throw AnalysisKitError.message("analysis input budget must be greater than 8,000 bytes.")
        }
        guard question.utf8.count + 4_000 < maxInputBytes else {
            throw AnalysisKitError.message("the question is too long for the configured analysis input budget.")
        }
        if estimatedInputBytes(question: question, context: conversation) <= maxInputBytes {
            return try provider.answer(question: question, about: conversation)
        }

        let summaryQuestion = """
        Extract facts from this conversation chunk that help answer the user's question. Keep dates, decisions, commitments, amounts and speaker attribution when available. Use at most 150 words. Do not invent missing details. If nothing is relevant, say so briefly. The user's question is: \(question)
        """
        var summaries = try chunks(of: conversation, for: summaryQuestion).map { chunk in
            try provider.answer(
                question: summaryQuestion,
                about: contextWith(chunk, source: conversation.sourceName, name: conversation.conversationName))
        }

        let reductionQuestion = """
        Combine these intermediate notes into concise, non-redundant evidence for answering the user's question. Preserve dates, decisions, commitments, amounts and speaker attribution. Use at most 150 words. Do not invent details. The user's question is: \(question)
        """
        for _ in 0..<8 {
            let combined = summaryContext(summaries, source: conversation.sourceName,
                                          name: conversation.conversationName)
            if estimatedInputBytes(question: question, context: combined) <= maxInputBytes {
                return try provider.answer(question: question, about: combined)
            }

            let reductionChunks = try chunks(of: combined, for: reductionQuestion)
            let next = try reductionChunks.map { chunk in
                try provider.answer(
                    question: reductionQuestion,
                    about: contextWith(chunk, source: conversation.sourceName,
                                       name: conversation.conversationName))
            }
            let oldBytes = summaries.reduce(0) { $0 + $1.utf8.count }
            let newBytes = next.reduce(0) { $0 + $1.utf8.count }
            if next.count >= summaries.count && newBytes >= oldBytes {
                throw AnalysisKitError.message(
                    "could not reduce the conversation summaries below the model input budget. Try narrowing the selection with --from, --to, --party or --mailbox.")
            }
            summaries = next
        }
        throw AnalysisKitError.message(
            "could not reduce the conversation summaries below the model input budget. Try narrowing the selection with --from, --to, --party or --mailbox.")
    }

    private func chunks(of context: ConversationContext, for question: String) throws -> [[ConversationEntry]] {
        let emptyContext = ConversationContext(
            sourceName: context.sourceName, conversationName: context.conversationName, entries: [])
        let available = maxInputBytes - estimatedInputBytes(question: question, context: emptyContext) - 256
        guard available > 1_024 else {
            throw AnalysisKitError.message("the question and prompt leave too little space for conversation text.")
        }

        var result: [[ConversationEntry]] = []
        var current: [ConversationEntry] = []
        for entry in context.entries {
            let header = ConversationEntry(timestamp: entry.timestamp, conversation: entry.conversation,
                                           sender: entry.sender, text: "")
            let textBudget = available - renderedEntryBytes(header)
            guard textBudget > 0 else {
                throw AnalysisKitError.message("conversation labels are too long for the model input budget.")
            }
            let fragments = split(entry.text, maxBytes: textBudget)
            for fragment in fragments {
                let item = ConversationEntry(timestamp: entry.timestamp, conversation: entry.conversation,
                                             sender: entry.sender, text: fragment)
                let candidate = current + [item]
                let candidateContext = ConversationContext(sourceName: context.sourceName,
                                                           conversationName: context.conversationName,
                                                           entries: candidate)
                if !current.isEmpty && estimatedInputBytes(question: question, context: candidateContext) > maxInputBytes {
                    result.append(current)
                    current = [item]
                } else {
                    current = candidate
                }
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private func split(_ text: String, maxBytes: Int) -> [String] {
        guard text.utf8.count > maxBytes else { return [text] }
        var pieces: [String] = []
        var current = ""
        var byteCount = 0
        for character in text {
            let size = String(character).utf8.count
            if byteCount + size > maxBytes && !current.isEmpty {
                pieces.append(current)
                current = ""
                byteCount = 0
            }
            current.append(character)
            byteCount += size
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }

    private func estimatedInputBytes(question: String, context: ConversationContext) -> Int {
        2_048 + question.utf8.count + context.sourceName.utf8.count
            + context.conversationName.utf8.count
            + context.entries.reduce(0) { $0 + renderedEntryBytes($1) }
    }

    private func renderedEntryBytes(_ entry: ConversationEntry) -> Int {
        (entry.timestamp.map { "[\($0)] ".utf8.count } ?? 0)
            + entry.conversation.utf8.count + 3 + entry.sender.utf8.count + 2
            + entry.text.utf8.count + 1
    }

    private func contextWith(_ entries: [ConversationEntry], source: String, name: String) -> ConversationContext {
        ConversationContext(
            sourceName: source,
            conversationName: name,
            entries: entries)
    }

    private func summaryContext(_ summaries: [String], source: String, name: String) -> ConversationContext {
        ConversationContext(
            sourceName: source,
            conversationName: name,
            entries: summaries.enumerated().map { index, summary in
                ConversationEntry(timestamp: nil, conversation: name, sender: "Summary \(index + 1)",
                                  text: summary)
            })
    }
}
