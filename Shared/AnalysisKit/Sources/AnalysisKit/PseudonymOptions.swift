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
        name: .customLong("subjects-file"),
        // The shell turns `--subjects-file ./*.json` into one option with several values.
        parsing: .upToNextOption,
        help: ArgumentHelp(
            "JSON files of people and entities to mask, or to send in the clear. Takes several, such as ./*.json, up to the next option. Repeatable. Combines with --subject.",
            valueName: "path"))
    public var subjectsFiles: [String] = []

    @Option(
        help: ArgumentHelp(
            "Mask this term in this run, even if a subjects file keeps it. Repeatable.", valueName: "term"))
    public var redact: [String] = []

    @Option(
        help: ArgumentHelp(
            "Send this name in the clear in this run. Repeatable.", valueName: "name"))
    public var keep: [String] = []

    @Flag(help: "Print the mapping (with real names), notes, masked question and masked transcript. Sends nothing and needs no API key.")
    public var dryRun = false

    public init() {}

    /// Runs before the command loads anything, so that a mistake does not cost a long wait.
    public func validate() throws {
        _ = try resolvedSubjects()
    }

    /// The subjects of the files in order, then those of `--subject`, `--redact` and `--keep`.
    public func resolvedSubjects() throws -> [AnalysisSubject] {
        try AnalysisSubject.merge(
            file: SubjectsFile.load(paths: subjectsFiles),
            subjects: AnalysisSubject.parse(subjects), redact: redact, keep: keep)
    }
}
