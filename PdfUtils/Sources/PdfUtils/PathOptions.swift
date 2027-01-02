import ArgumentParser

/// What to read. Shared by the subcommands.
struct PathOptions: ParsableArguments {
    @Argument(help: ArgumentHelp("PDFs, or folders searched at any depth.", valueName: "path"))
    var positional: [String] = []

    @Option(
        name: .customLong("path"),
        help: ArgumentHelp("Same as a path without the option. Repeatable.", valueName: "path"))
    var named: [String] = []

    var paths: [String] { named + positional }

    mutating func validate() throws {
        if paths.isEmpty { throw ValidationError("Give at least one PDF or folder.") }
    }
}
