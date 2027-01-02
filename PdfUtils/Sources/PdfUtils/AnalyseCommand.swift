import AnalysisKit
import ArgumentParser
import Foundation

struct AnalyseCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "analyse",
        abstract: "Ask an LLM a question about PDFs.",
        discussion: """
            Requires OPENAI_API_KEY, except with --dry-run. The text of every selected PDF is sent, with \
            file names, email addresses, phone numbers and URLs replaced by placeholders. \
            Other names inside the documents are sent as they are, unless --subject, --subjects-file or \
            --redact lists them.
            """)

    @OptionGroup var input: PathOptions

    @Option(name: [.customShort("q"), .customLong("question")], help: "Question to ask about the PDFs.")
    var question: String

    @Option(help: "LLM provider (currently: openai).")
    var provider = "openai"

    @Option(help: "Provider model name (default: gpt-5.4-mini).")
    var model = "gpt-5.4-mini"

    @OptionGroup var pseudonyms: PseudonymOptions
    @OptionGroup var limits: InputLimitOptions

    func run() throws {
        _ = try AnalysisProviderRegistry.make(provider: provider, model: model)
        // Fail before reading the PDFs: OCR can take a long time.
        if !pseudonyms.dryRun, provider.lowercased() == "openai",
            (ProcessInfo.processInfo.environment["OPENAI_API_KEY"] ?? "").isEmpty
        {
            throw PdfError.message("OPENAI_API_KEY is not set.")
        }

        let corpus = try PdfReader.load(paths: input.paths)
        // Senders are file names here, and part of one ("budget") is an ordinary word.
        let analysis = AnalysisRun(
            question: question, subjects: try pseudonyms.resolvedSubjects(),
            provider: provider, model: model, dryRun: pseudonyms.dryRun, partialNames: false,
            maxInputTokens: limits.maxInputTokens, chunking: !limits.noChunking)
        print(try analysis.output(for: Self.context(for: corpus.pages)))
        guard !pseudonyms.dryRun else { return }
        Log.info(
            "Analysed \(corpus.pages.count) page(s) from \(corpus.documents) PDF(s) with \(provider) / \(model)."
        )
    }

    /// One entry per page. AnalysisKit replaces conversation and sender labels, including where
    /// they occur in the text, so both are the file's name with its `.pdf` extension (a bare
    /// "budget" label would blank out the word). The page number goes in the timestamp field,
    /// which is sent unchanged.
    static func context(for pages: [PdfPageText]) -> ConversationContext {
        ConversationContext(
            sourceName: "PDF documents",
            conversationName: "all selected PDFs",
            entries: pages.map {
                ConversationEntry(
                    timestamp: "page \($0.page)", conversation: $0.document, sender: $0.document,
                    text: $0.text)
            })
    }
}
