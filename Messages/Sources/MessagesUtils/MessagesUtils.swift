import ArgumentParser
import CLIKit
import ChatKit

typealias ListCommand = ChatListCommand<StoreOptions>
typealias StatsCommand = ChatStatsCommand<StoreOptions>
typealias TopicsCommand = ChatTopicsCommand<StoreOptions>
typealias AnalyseCommand = ChatAnalyseCommand<StoreOptions>

// Not called `MessagesUtils`: a type sharing its module's name makes qualified lookups ambiguous.
@main
struct MessagesUtilsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "messages-utils",
        abstract: "Export, list and analyse Messages conversations.",
        version: Tool.version,
        subcommands: [ExportCommand.self, ListCommand.self, StatsCommand.self, TopicsCommand.self, AnalyseCommand.self])

    /// `messages-utils --party X` still exports. Without any arguments it prints the help.
    static func main() {
        main(LegacyArguments.inserting("export", in: Array(CommandLine.arguments.dropFirst())))
    }
}
