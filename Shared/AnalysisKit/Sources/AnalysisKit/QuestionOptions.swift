import ArgumentParser

/// The question of every `analyse` command. Never positional: `pdf-utils` takes paths there, and
/// `--subjects-file` would take the question for another file.
public struct QuestionOptions: ParsableArguments {
    @Option(
        name: [.customShort("q"), .customLong("question")],
        help: ArgumentHelp("Question to ask about the selection.", valueName: "text"))
    public var question: String

    public init() {}

    public func validate() throws {
        if question.allSatisfy(\.isWhitespace) { throw ValidationError("--question needs a text.") }
    }
}
