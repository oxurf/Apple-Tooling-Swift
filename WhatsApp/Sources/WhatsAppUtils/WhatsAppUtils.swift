import ArgumentParser
import CLIKit
import ChatKit

typealias ListCommand = ChatListCommand<StoreOptions>
typealias StatsCommand = ChatStatsCommand<StoreOptions>
typealias TopicsCommand = ChatTopicsCommand<StoreOptions>
typealias AnalyseCommand = ChatAnalyseCommand<StoreOptions>

// Not called `WhatsAppUtils`: a type sharing its module's name makes qualified lookups ambiguous.
@main
struct WhatsAppUtilsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "whatsapp-utils",
        abstract: "Export, list and analyse WhatsApp chats.",
        version: Tool.version,
        subcommands: [ExportCommand.self, ListCommand.self, StatsCommand.self, TopicsCommand.self, AnalyseCommand.self])

    /// `whatsapp-utils --party X` still exports. Without any arguments it prints the help.
    static func main() {
        main(LegacyArguments.inserting("export", in: Array(CommandLine.arguments.dropFirst())))
    }
}
