import ArgumentParser

/// The `--path` option shared by the subcommands.
struct PathOptions: ParsableArguments {
    @Option(
        name: .customLong("path"),
        help: "A PDF, or a folder searched at any depth. Repeat to read several.")
    var paths: [String] = []

    mutating func validate() throws {
        if paths.isEmpty {
            throw ValidationError("Give at least one --path.")
        }
    }
}
