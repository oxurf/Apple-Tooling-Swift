import ArgumentParser
import XCTest

@testable import AnalysisKit

private typealias Message = (conversation: String, sender: String, text: String)

private func context(_ messages: [Message]) -> ConversationContext {
    ConversationContext(
        sourceName: "Test", conversationName: "Test",
        entries: messages.map {
            ConversationEntry(timestamp: nil, conversation: $0.conversation, sender: $0.sender, text: $0.text)
        })
}

private func withFile<T>(_ json: String, in folder: URL? = nil, _ body: (URL) throws -> T) throws -> T {
    let url = (folder ?? FileManager.default.temporaryDirectory)
        .appendingPathComponent("subjects-\(UUID().uuidString).json")
    try Data(json.utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    return try body(url)
}

private func readSubjects(_ json: String) throws -> [AnalysisSubject] {
    try withFile(json) { try SubjectsFile.load(path: $0.path) }
}

final class SubjectsFileTests: XCTestCase {
    func testReadsEveryKeyAndTheDefaults() throws {
        let subjects = try readSubjects(
            """
            [
              {"name": " Ana López ", "aliases": ["Ana", "López, Ana"], "role": "my landlord"},
              {"name": "Acme Ltd", "type": "entity", "keep": true}
            ]
            """)
        XCTAssertEqual(
            subjects,
            [
                try AnalysisSubject(name: "Ana López", aliases: ["Ana", "López, Ana"], role: "my landlord"),
                try AnalysisSubject(name: "Acme Ltd", kind: .entity, keep: true),
            ])
        XCTAssertEqual(subjects[0].kind, .person)
        XCTAssertFalse(subjects[0].keep)
    }

    func testRejectsInvalidEntriesNamingTheFileAndEntry() throws {
        let invalid = [
            (#"{"name": "Bob", "alias": ["B"]}"#, "unknown key 'alias'"),
            (#"{"aliases": ["B"]}"#, "'name'"),
            (#"{"name": "  "}"#, "'name'"),
            (#"{"name": 3}"#, "'name'"),
            (#"{"name": "Bob", "aliases": "B"}"#, "'aliases'"),
            (#"{"name": "Bob", "aliases": null}"#, "'aliases'"),
            (#"{"name": "Bob", "aliases": ["B", 3]}"#, "'aliases'"),
            (#"{"name": "Bob", "aliases": ["B", " "]}"#, "'aliases'"),
            (#"{"name": "Bob", "type": "company"}"#, "'type'"),
            (#"{"name": "Bob", "role": ["x"]}"#, "'role'"),
            (#"{"name": "Bob", "keep": "yes"}"#, "'keep'"),
            (#"{"name": "Bob", "keep": 1}"#, "'keep'"),
            (#"{"name": "person  2"}"#, "pseudonym"),
            (#""Bob""#, "object"),
        ]
        for (entry, expected) in invalid {
            try withFile(#"[{"name": "Ana"}, \#(entry)]"#) { url in
                XCTAssertThrowsError(try SubjectsFile.load(path: url.path), entry) { error in
                    let message = error.localizedDescription
                    for part in [url.path, "entry 2", expected] {
                        XCTAssertTrue(message.contains(part), "\(entry): \(message)")
                    }
                }
            }
        }
    }

    func testRejectsAFileThatIsNotAListOfSubjects() throws {
        for json in ["", "[{", #"{"name": "Ana"}"#] {
            XCTAssertThrowsError(try readSubjects(json), json) { error in
                XCTAssertFalse(error.localizedDescription.contains("entry"), error.localizedDescription)
            }
        }
        XCTAssertThrowsError(try SubjectsFile.load(path: "/nonexistent/people.json"))
        XCTAssertThrowsError(try readSubjects(#"[{"name": "Ana", "aliases": ["A"]}, {"name": "Bob", "aliases": ["a"]}]"#))
    }

    func testExpandsATilde() throws {
        // Any folder below the home folder will do; the temporary one may be elsewhere.
        let home = FileManager.default.homeDirectoryForCurrentUser
        let caches = home.appendingPathComponent("Library/Caches")
        try withFile(#"[{"name": "Ana"}]"#, in: caches) { url in
            let path = "~/Library/Caches/\(url.lastPathComponent)"
            XCTAssertEqual(try SubjectsFile.load(path: path).map(\.name), ["Ana"])
        }
    }

    func testPseudonymLikeNamesAreRejectedOnTheCommandLineToo() {
        for name in ["Person 1", "entity 2", "Participant 3", "Conversation 4"] {
            XCTAssertThrowsError(try AnalysisSubject.parse([name]), name)
        }
        XCTAssertNoThrow(try AnalysisSubject.parse(["Person", "Entity 2 Ltd"]))
    }
}

final class SubjectMergeTests: XCTestCase {
    private func merge(_ file: [AnalysisSubject], _ values: [String]) throws -> [AnalysisSubject] {
        try AnalysisSubject.merge(file: file, subjects: AnalysisSubject.parse(values))
    }

    func testTheSameNameAddsAliases() throws {
        let file = [
            try AnalysisSubject(name: "Ana López", aliases: ["Ana"], role: "my landlord"),
            try AnalysisSubject(name: "Acme", kind: .entity, keep: true),
        ]
        XCTAssertEqual(
            try merge(file, ["ana lópez=ANA,ana@example.com", "Bob", "Acme=Acme Ltd"]),
            [
                try AnalysisSubject(name: "Ana López", aliases: ["Ana", "ana@example.com"], role: "my landlord"),
                try AnalysisSubject(name: "Acme", aliases: ["Acme Ltd"], kind: .entity, keep: true),
                try AnalysisSubject(name: "Bob"),
            ])
    }

    func testAnyOtherSharedIdentifierIsAnError() throws {
        let file = [
            try AnalysisSubject(name: "Ana López", aliases: ["Ana"]),
            try AnalysisSubject(name: "Bob", aliases: ["+39 333 123 4567"]),
        ]
        XCTAssertThrowsError(try merge(file, ["Ana=ana@example.com"]))
        // Introduced by the merge: each list is valid by itself.
        XCTAssertThrowsError(try merge(file, ["Ana López=333 123 4567"]))
    }

    func testOptionsCombineTheFileAndTheCommandLine() throws {
        try withFile(#"[{"name": "Ana López", "aliases": ["Ana"]}]"#) { url in
            let options = try PseudonymOptions.parse(["--subjects-file", url.path, "--subject", "Bob=B", "--dry-run"])
            XCTAssertEqual(try options.resolvedSubjects().map(\.name), ["Ana López", "Bob"])
            XCTAssertTrue(options.dryRun)
            XCTAssertThrowsError(try PseudonymOptions.parse(["--subjects-file", url.path, "--subject", "Bob=Ana"]))
        }
        XCTAssertThrowsError(try PseudonymOptions.parse(["--subjects-file", "/nonexistent/people.json"]))
        XCTAssertEqual(try PseudonymOptions.parse([]).resolvedSubjects(), [])
    }
}

final class SeveralSubjectsFilesTests: XCTestCase {
    func testFilesCombineInOrderWithTheCommandLine() throws {
        try withFile(#"[{"name": "Ana"}, {"name": "Falcon", "type": "entity"}]"#) { first in
            try withFile(#"[{"name": "Bob"}]"#) { second in
                let options = try PseudonymOptions.parse([
                    "--subjects-file", first.path, "--subjects-file", second.path, "--subject", "Bob=B", "--subject", "Zoe",
                ])
                XCTAssertEqual(
                    try options.resolvedSubjects(),
                    [
                        try AnalysisSubject(name: "Ana"), try AnalysisSubject(name: "Falcon", kind: .entity),
                        try AnalysisSubject(name: "Bob", aliases: ["B"]), try AnalysisSubject(name: "Zoe"),
                    ])
            }
        }
    }

    /// The messaging and mail commands also accept the question as a positional argument.
    private struct Command: ParsableCommand {
        @Argument var question: String?
        @Option(name: .shortAndLong) var query: String?
        @OptionGroup var pseudonyms: PseudonymOptions
    }

    func testAShellWildcardGivesSeveralFilesToOneOption() throws {
        try withFile(#"[{"name": "Ana"}]"#) { first in
            try withFile(#"[{"name": "Bob"}]"#) { second in
                let (a, b) = (first.path, second.path)
                for arguments in [
                    ["--subjects-file", a, b, "-q", "why?"], ["-q", "why?", "--subjects-file", a, b],
                    ["-q", "why?", "--subjects-file", a, "--dry-run", "--subjects-file", b],
                    ["-q", "why?", "--subjects-file=\(a)", b],
                ] {
                    let command = try Command.parse(arguments)
                    XCTAssertEqual(command.query, "why?")
                    XCTAssertNil(command.question)
                    XCTAssertEqual(try command.pseudonyms.resolvedSubjects().map(\.name), ["Ana", "Bob"])
                }

                XCTAssertEqual(try Command.parse(["why?", "--subjects-file", a, b]).question, "why?")
                XCTAssertEqual(try Command.parse(["--subjects-file", a, b, "--dry-run", "why?"]).question, "why?")
                // Taken for a file, which must fail instead of running without a question.
                XCTAssertThrowsError(try Command.parse(["--subjects-file", a, b, "why?"]))
                XCTAssertThrowsError(try Command.parse(["--subjects-file"]))
            }
        }
    }

    func testASubjectInTwoFilesIsAnErrorNamingBoth() throws {
        try withFile(#"[{"name": "Ana López", "aliases": ["Ana"]}]"#) { first in
            for json in [#"[{"name": "ana lópez", "keep": true}]"#, #"[{"name": "Ana Ruiz", "aliases": ["Ana"]}]"#] {
                try withFile(json) { second in
                    XCTAssertThrowsError(try SubjectsFile.load(paths: [first.path, second.path]), json) { error in
                        XCTAssertTrue(error.localizedDescription.contains(first.path))
                        XCTAssertTrue(error.localizedDescription.contains(second.path))
                    }
                }
            }
        }
    }
}

final class OverrideTests: XCTestCase {
    private func file() throws -> [AnalysisSubject] {
        [
            try AnalysisSubject(name: "Ana López", aliases: ["Ana", "ana@example.com", "+39 333 123 4567"]),
            try AnalysisSubject(name: "Acme Ltd", aliases: ["Acme"], kind: .entity, keep: true),
        ]
    }

    private func merge(redact: [String] = [], keep: [String] = []) throws -> [AnalysisSubject] {
        try AnalysisSubject.merge(file: file(), subjects: [], redact: redact, keep: keep)
    }

    func testRedactAddsAnEntityOrTurnsKeepOff() throws {
        XCTAssertEqual(
            try merge(redact: [" Via Roma 12 ", "via roma  12"]), try file() + [AnalysisSubject(name: "Via Roma 12", kind: .entity)])
        for term in ["acme ltd", "Acme"] {
            let merged = try merge(redact: [term])
            XCTAssertEqual(merged.map(\.name), ["Ana López", "Acme Ltd"])
            XCTAssertEqual(merged.map(\.keep), [false, false])
        }
        // Already masked by a subject.
        XCTAssertEqual(try merge(redact: ["Ana", "333 123 4567"]), try file())
    }

    func testKeepTurnsASubjectOnOrSendsTheName() throws {
        XCTAssertEqual(try merge(keep: ["ana lópez"]).map(\.keep), [true, true])
        XCTAssertEqual(
            try merge(keep: ["Initech"]), try file() + [AnalysisSubject(name: "Initech", kind: .entity, keep: true)])
    }

    func testKeepWithAnAliasNamesTheSubject() {
        for alias in ["Ana", "ana@example.com", "333 123 4567"] {
            XCTAssertThrowsError(try merge(keep: [alias]), alias) { error in
                XCTAssertTrue(error.localizedDescription.contains("--keep 'Ana López'"), error.localizedDescription)
            }
        }
    }

    func testContradictionsAreErrors() throws {
        for (redact, keep) in [
            ("Initech", "initech"), ("Acme Ltd", "Acme Ltd"), ("Acme", "Acme Ltd"), ("ana@example.com", "Ana López"),
            ("Via Roma", "Hotel Via Roma"), ("333 123 9999", "+39 333 123 9999"),
        ] {
            XCTAssertThrowsError(try merge(redact: [redact], keep: [keep]), "\(redact) / \(keep)")
        }
        // Part of a name that the file keeps.
        XCTAssertThrowsError(try merge(redact: ["Ltd"]))
        XCTAssertNoThrow(try merge(redact: ["Lt"]))
    }

    func testRejectsMeEmptyTermsAndPseudonyms() {
        for term in ["Me", " me ", "", " ", "Person 1"] {
            XCTAssertThrowsError(try merge(redact: [term]), term)
            XCTAssertThrowsError(try merge(keep: [term]), term)
        }
    }

    func testOptionsReachTheMergeAndFailWhenParsing() throws {
        let options = try PseudonymOptions.parse(["--redact", "Via Roma 12", "--redact", "Falcon", "--keep", "Acme, Inc"])
        XCTAssertEqual(try options.resolvedSubjects().map(\.name), ["Via Roma 12", "Falcon", "Acme, Inc"])
        XCTAssertThrowsError(try PseudonymOptions.parse(["--redact", "Falcon", "--keep", "falcon"]))
    }

    func testMaskingWithOverrides() throws {
        let subjects = try merge(redact: ["Via Roma 12", "Acme"], keep: ["Ana López"])
        let result = ConversationAnonymizer.anonymize(
            context([("G", "ana@example.com", "via roma 12, acme, Via Roma 123")]), subjects: subjects)
        XCTAssertEqual(
            result.context.transcript, "Conversation 1 / Ana López: Entity 2, Entity 1, Via Roma 123")
        XCTAssertEqual(result.restore("Entity 2 and Entity 1"), "Via Roma 12 and Acme Ltd")
    }

    func testAKeptSenderStaysAmbiguousWithAnother() throws {
        let subjects = try AnalysisSubject.merge(file: [], subjects: [], keep: ["Ana López"])
        let result = ConversationAnonymizer.anonymize(
            context([("G", "Ana López", "a"), ("G", "Ana Ruiz", "b")]), subjects: subjects)
        XCTAssertThrowsError(try result.mask("What did Ana say?"))
    }

    func testAKeptFileNameLeavesItsWordsAlone() throws {
        let subjects = try AnalysisSubject.merge(file: [], subjects: [], keep: ["Budget 2025.pdf"])
        let result = ConversationAnonymizer.anonymize(
            context([("Budget 2025.pdf", "Budget 2025.pdf", "The budget")]), subjects: subjects, partialNames: false)
        XCTAssertEqual(result.context.transcript, "Budget 2025.pdf / Budget 2025.pdf: The budget")
    }

    func testWarningSuggestsKeepWhichSilencesIt() throws {
        for (keep, count) in [([String](), 1), (["Marco Rossi"], 0)] {
            var warnings: [String] = []
            _ = try AnalysisRun(
                question: "What did Marco Rossi say?",
                subjects: AnalysisSubject.merge(file: [], subjects: [], keep: keep),
                provider: "openai", model: "m", dryRun: true
            ).output(
                for: context([("G", "Bob", "Hi")]), using: OpenAIAnalysisProvider(model: "m"),
                warn: { warnings.append($0) })
            XCTAssertEqual(warnings.count, count)
            XCTAssertTrue(warnings.allSatisfy { $0.contains("--keep 'Marco Rossi'") })
        }
    }
}

final class EntityAndKeepTests: XCTestCase {
    private func anonymize(
        _ messages: [Message], _ subjects: [AnalysisSubject], partialNames: Bool = true
    ) -> ConversationAnonymizer.Result {
        ConversationAnonymizer.anonymize(context(messages), subjects: subjects, partialNames: partialNames)
    }

    func testPeopleAndEntitiesAreNumberedSeparatelyAndKeptOnesNotAtAll() throws {
        let result = anonymize(
            [("G", "Bob", "Ana, Falcon, Acme, Carla, Heron")],
            [
                try AnalysisSubject(name: "Ana"),
                try AnalysisSubject(name: "Falcon", kind: .entity),
                try AnalysisSubject(name: "Acme", kind: .entity, keep: true),
                try AnalysisSubject(name: "Carla"),
                try AnalysisSubject(name: "Heron", kind: .entity),
            ])
        XCTAssertEqual(result.context.entries[0].text, "Person 1, Entity 1, Acme, Person 2, Entity 2")
        XCTAssertFalse(result.mapping.contains { $0.pseudonym == "Acme" })
    }

    func testEntityMatchesOnlyInFullAndIsRestored() throws {
        let falcon = try AnalysisSubject(name: "Project Falcon", aliases: ["Falcon"], kind: .entity)
        let result = anonymize([("G", "Bob", "Falcon is late. Falcons fly.")], [falcon])
        XCTAssertEqual(result.context.entries[0].text, "Entity 1 is late. Falcons fly.")
        XCTAssertEqual(
            try result.mask("Is Project Falcon the Project Bob leads?"), "Is Entity 1 the Project Participant 1 leads?")
        XCTAssertEqual(result.restore("Entity 1 is late"), "Project Falcon is late")
    }

    func testKeptNameIsSentAndItsAliasesAreReplacedByIt() throws {
        let acme = try AnalysisSubject(
            name: "Acme Ltd", aliases: ["Acme", "info@acme.com", "+39 333 123 4567"], kind: .entity, keep: true)
        let result = anonymize(
            [("G", "info@acme.com", "acme ltd: write to info@acme.com or 333 123 4567")], [acme])
        XCTAssertEqual(result.context.entries[0].sender, "Acme Ltd")
        XCTAssertEqual(result.context.entries[0].text, "Acme Ltd: write to Acme Ltd or Acme Ltd")
        XCTAssertEqual(result.restore("Acme Ltd agreed"), "Acme Ltd agreed")
    }

    func testKeptPersonCausesNoUnmappedNameWarning() throws {
        let result = anonymize([("G", "Bob", "Hi")], [try AnalysisSubject(name: "Marco Rossi", keep: true)])
        let masked = try result.maskedQuestion("What did Marco Rossi say?")
        XCTAssertEqual(masked.text, "What did Marco Rossi say?")
        XCTAssertEqual(masked.unmappedNames(), [])
    }

    func testTitlesAgreeWithTheText() throws {
        let messages: [Message] = [("Falcon", "Bob", "Falcon"), ("Acme", "Bob", "Acme"), ("Ana", "Ana", "Ana")]
        let result = anonymize(
            messages,
            [
                try AnalysisSubject(name: "Project Falcon", aliases: ["Falcon"], kind: .entity),
                try AnalysisSubject(name: "Acme", kind: .entity, keep: true),
                try AnalysisSubject(name: "Ana"),
            ])
        XCTAssertEqual(result.context.entries.map(\.conversation), ["Entity 1", "Acme", "Conversation 1"])
        XCTAssertEqual(result.context.entries.map(\.text), ["Entity 1", "Acme", "Person 1"])

        let kept = anonymize([("Ana", "Ana", "Ana")], [try AnalysisSubject(name: "Ana", keep: true)])
        XCTAssertEqual(kept.context.transcript, "Ana / Ana: Ana")
    }

    func testAnEntityThatIsASenderCompetesForPartialNames() throws {
        let messages: [Message] = [("G", "Ana López", "a"), ("G", "Ana Ruiz", "b")]
        for kind in [AnalysisSubject.Kind.person, .entity] {
            let ana = try AnalysisSubject(name: "Ana López", kind: kind, keep: true)
            XCTAssertThrowsError(try anonymize(messages, [ana]).mask("What did Ana say?")) { error in
                XCTAssertTrue(error.localizedDescription.contains("Ana López"))
                XCTAssertTrue(error.localizedDescription.contains("Ana Ruiz"))
            }
        }

        let file = try AnalysisSubject(name: "Budget 2025.pdf", kind: .entity, keep: true)
        let pdf = anonymize([("Budget 2025.pdf", "Budget 2025.pdf", "The budget")], [file], partialNames: false)
        XCTAssertEqual(pdf.context.transcript, "Budget 2025.pdf / Budget 2025.pdf: The budget")
        XCTAssertEqual(try pdf.mask("Is the Budget final?"), "Is the Budget final?")
    }
}

final class DryRunSectionTests: XCTestCase {
    func testListsKeptAndMissingSubjects() throws {
        let run = AnalysisRun(
            question: "What about Carla?",
            subjects: [
                try AnalysisSubject(name: "Ana López", aliases: ["Ana"]),
                try AnalysisSubject(name: "Zoe", aliases: ["zoe@example.com"]),
                try AnalysisSubject(name: "Carla"),
                try AnalysisSubject(name: "Acme Ltd", aliases: ["Acme"], kind: .entity, keep: true),
                try AnalysisSubject(name: "Initech", kind: .entity, keep: true),
            ], provider: "openai", model: "m", dryRun: true)
        let output = try run.output(
            for: context([("G", "Bob", "Ana joined Acme")]),
            using: OpenAIAnalysisProvider(model: "m"), warn: { _ in })
        XCTAssertEqual(
            output,
            """
            Mapping (real names; never sent):
            Person 1 = Ana López, Ana
            Person 3 = Carla
            Participant 1 = Bob
            Conversation 1 = G

            Sent in the clear:
            Acme Ltd

            Not found in this selection:
            Zoe, zoe@example.com
            Initech

            Size (estimated):
            about 631 tokens; the limit of m is not known, so 50,000 is assumed; set it with --max-input-tokens
            Fits in one request.

            Masked question:
            What about Person 3?

            Masked transcript:
            Conversation 1 / Participant 1: Person 1 joined Acme Ltd
            """)
    }
}
