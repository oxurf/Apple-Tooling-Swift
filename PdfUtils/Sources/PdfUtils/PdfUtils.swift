import ArgumentParser

// Not called `PdfUtils`: a type sharing its module's name makes qualified lookups ambiguous.
@main
struct PdfUtilsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "pdf-utils",
        abstract: "Analyse the PDFs in a folder.",
        subcommands: [AnalyseCommand.self, TopicsCommand.self])
}
