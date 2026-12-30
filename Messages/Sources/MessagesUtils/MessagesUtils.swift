import ArgumentParser

// Not called `MessagesUtils`: a type sharing its module's name makes qualified lookups ambiguous.
@main
struct MessagesUtilsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "messages-utils",
        abstract: "Export, list and analyse Messages chats.",
        subcommands: [ExportCommand.self, ListCommand.self, StatsCommand.self, TopicsCommand.self, AnalyseCommand.self],
        defaultSubcommand: ExportCommand.self)
}
