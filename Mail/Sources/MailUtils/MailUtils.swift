import ArgumentParser
import CLIKit

// The type is deliberately not called `MailUtils`: a type sharing its module's name makes
// qualified name lookups ambiguous.
@main
struct MailUtilsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mail-utils",
        abstract: "Export, list and analyse Mail conversations.",
        version: Tool.version,
        subcommands: [ExportCommand.self, ListCommand.self, StatsCommand.self, TopicsCommand.self, AnalyseCommand.self]
    )
}
