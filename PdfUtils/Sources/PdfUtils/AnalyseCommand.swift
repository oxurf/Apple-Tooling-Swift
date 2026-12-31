import AnalysisKit
import ArgumentParser
import Foundation

struct AnalyseCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "analyse",
        abstract: "Ask an LLM a question about the PDFs in a folder.",
        discussion: """
            Requires OPENAI_API_KEY. The text of every PDF under the folder is sent, with \
            file names, email addresses, phone numbers and URLs replaced by placeholders. \
            Other names inside the documents are sent as they are.
            """)

    @Argument(help: "Folder holding the PDFs, searched at any depth.")
    var folder: String

    @Argument(help: "Positional form of the question. Prefer --question.")
    var positionalQuestion: String?

    @Option(name: [.customShort("q"), .customLong("question")], help: "Question to ask about the PDFs.")
    var questionOption: String?

    @Option(help: "LLM provider (currently: openai).")
    var provider = "openai"

    @Option(help: "Provider model name (default: gpt-5.4-mini).")
    var model = "gpt-5.4-mini"

    mutating func validate() throws {
        guard questionOption != nil || positionalQuestion != nil else {
            throw ValidationError("Provide a question with --question (or as a positional argument).")
        }
        guard questionOption == nil || positionalQuestion == nil else {
            throw ValidationError("Provide the question with --question or as a positional argument, not both.")
        }
    }

    func run() throws {
        let question = questionOption ?? positionalQuestion ?? ""
        let llm = try AnalysisProviderRegistry.make(provider: provider, model: model)
        // Fail before reading the PDFs: OCR can take a long time.
        if provider.lowercased() == "openai",
            (ProcessInfo.processInfo.environment["OPENAI_API_KEY"] ?? "").isEmpty
        {
            throw PdfError.message("OPENAI_API_KEY is not set.")
        }

        let corpus = try PdfReader.load(folder: folder)
        let anonymized = ConversationAnonymizer.anonymize(Self.context(for: corpus.pages))
        let answer = try ConversationAnalyzer(provider: llm)
            .answer(question: question, about: anonymized.context)
        print(anonymized.restore(answer))
        Log.info(
            "Analysed \(corpus.pages.count) page(s) from \(corpus.documents) PDF(s) with \(provider) / \(model)."
        )
    }

    /// One entry per page. AnalysisKit replaces conversation and sender labels, including where
    /// they occur in the text, so both are the file's path with its `.pdf` extension (a bare
    /// "budget" label would blank out the word). The page number goes in the timestamp field,
    /// which is sent unchanged.
    static func context(for pages: [PdfPageText]) -> ConversationContext {
        ConversationContext(
            sourceName: "PDF documents",
            conversationName: "all PDFs in the folder",
            entries: pages.map {
                ConversationEntry(
                    timestamp: "page \($0.page)", conversation: $0.document, sender: $0.document,
                    text: $0.text)
            })
    }
}
