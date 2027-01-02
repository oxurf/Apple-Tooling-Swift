import ArgumentParser

/// The options of every `analyse` command that control what is masked.
public struct PseudonymOptions: ParsableArguments {
    @Option(
        name: .customLong("subject"),
        help: ArgumentHelp(
            "Give one person's names, addresses and numbers a single pseudonym. Repeatable.",
            valueName: "Name=alias,alias"))
    public var subjects: [String] = []

    @Option(
        help: ArgumentHelp(
            "JSON file of people and entities to mask, or to send in the clear. Combines with --subject.",
            valueName: "path"))
    public var subjectsFile: String?

    @Flag(help: "Print the mapping (with real names), masked question and masked transcript. Sends nothing and needs no API key.")
    public var dryRun = false

    public init() {}

    /// Runs before the command loads anything, so that a mistake does not cost a long wait.
    public func validate() throws {
        _ = try resolvedSubjects()
    }

    /// The subjects of the file, then those of `--subject`.
    public func resolvedSubjects() throws -> [AnalysisSubject] {
        try AnalysisSubject.merge(
            file: subjectsFile.map(SubjectsFile.load(path:)) ?? [],
            subjects: AnalysisSubject.parse(subjects))
    }
}
