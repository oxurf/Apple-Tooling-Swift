import ArgumentParser
import CLIKit

@main
struct VoiceMemosUtils: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "voice-memos-utils",
        abstract: "Find Voice Memos recordings, and report when in the day they were started.",
        version: Tool.version,
        subcommands: [ListCommand.self, StatsCommand.self],
        defaultSubcommand: ListCommand.self)

    static func main() {
        main(translatingLegacyFlags(Array(CommandLine.arguments.dropFirst())))
    }

    /// Before the subcommands, `--stats` and `--histogram` were flags that could be used separately.
    static func translatingLegacyFlags(_ arguments: [String]) -> [String] {
        guard arguments.first?.hasPrefix("-") == true else { return arguments }
        let flags = arguments.filter { ["--stats", "--histogram"].contains($0) }
        guard !flags.isEmpty else { return arguments }
        var translated = ["stats"] + arguments.filter { $0 != "--stats" }
        if !flags.contains("--stats") { translated.append("--no-summary") }
        return translated
    }
}
