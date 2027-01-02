import ArgumentParser
import CLIKit

// Not called `PdfUtils`: a type sharing its module's name makes qualified lookups ambiguous.
@main
struct PdfUtilsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "pdf-utils",
        abstract: "Analyse PDFs.",
        version: Tool.version,
        subcommands: [TopicsCommand.self, AnalyseCommand.self])
}
