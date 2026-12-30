import ArgumentParser

// Not called `WhatsAppUtils`: a type sharing its module's name makes qualified lookups ambiguous.
@main
struct WhatsAppUtilsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "whatsapp-utils",
        abstract: "Export, list and analyse WhatsApp chats.",
        subcommands: [ExportCommand.self, ListCommand.self, StatsCommand.self, TopicsCommand.self, AnalyseCommand.self],
        defaultSubcommand: ExportCommand.self)
}
