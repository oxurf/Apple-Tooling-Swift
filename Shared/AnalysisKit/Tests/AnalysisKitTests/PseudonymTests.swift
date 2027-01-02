import XCTest

@testable import AnalysisKit

private func context(_ messages: [(conversation: String, sender: String, text: String)]) -> ConversationContext {
    ConversationContext(
        sourceName: "Test", conversationName: "Test",
        entries: messages.map {
            ConversationEntry(timestamp: nil, conversation: $0.conversation, sender: $0.sender, text: $0.text)
        })
}

private func anonymize(
    _ messages: [(conversation: String, sender: String, text: String)], subjects: [String] = [],
    partialNames: Bool = true
) throws -> ConversationAnonymizer.Result {
    ConversationAnonymizer.anonymize(
        context(messages), subjects: try AnalysisSubject.parse(subjects), partialNames: partialNames)
}

private final class StubProvider: ConversationAnalysisProvider {
    var questions: [String] = []
    var reply = "ok"

    func answer(question: String, about conversation: ConversationContext) throws -> String {
        questions.append(question)
        return reply
    }
}

final class QuestionMaskingTests: XCTestCase {
    private let group = [
        (conversation: "Trip to Rome", sender: "Me", text: "Hi"),
        (conversation: "Trip to Rome", sender: "Ana López", text: "Hello"),
        (conversation: "Trip to Rome", sender: "Will de Smith", text: "Hey"),
    ]

    func testMasksLabelsAndGenericIdentifiers() throws {
        let result = try anonymize(group)
        XCTAssertEqual(
            try result.mask("Did ana lópez join Trip to Rome? See www.x.com, x@y.org. Call +39 333 123 4567."),
            "Did Participant 2 join Conversation 1? See <URL> x@y.org. Call <PHONE>."
                .replacingOccurrences(of: "x@y.org", with: "<EMAIL>"))
    }

    func testUniquePartialNameResolves() throws {
        let result = try anonymize(group)
        XCTAssertEqual(try result.mask("What did Ana and Smith say?"), "What did Participant 2 and Participant 3 say?")
        XCTAssertEqual(try result.mask("Was López's plan kept?"), "Was Participant 2's plan kept?")
        XCTAssertEqual(try result.mask("Anaconda de Rome"), "Anaconda de Rome")
    }

    func testLowercasePartialIsKeptAndReported() throws {
        let masked = try anonymize(group).maskedQuestion("when will Ana pay?")
        XCTAssertEqual(masked.text, "when will Participant 2 pay?")
        XCTAssertEqual(masked.lowercasedNames, ["will"])
    }

    func testAmbiguousPartialNameListsTheMatches() throws {
        let result = try anonymize([("G", "Ana López", "a"), ("G", "Ana Ruiz", "b"), ("G", "Bob", "c")])
        XCTAssertThrowsError(try result.mask("What did Ana say?")) { error in
            XCTAssertTrue(error.localizedDescription.contains("Ana López"))
            XCTAssertTrue(error.localizedDescription.contains("Ana Ruiz"))
            XCTAssertFalse(error.localizedDescription.contains("Bob"))
        }
        XCTAssertEqual(try result.mask("What did Ana Ruiz say?"), "What did Participant 2 say?")
    }

    func testExactLabelBeatsAPartialName() throws {
        let result = try anonymize([("G", "Ana", "a"), ("G", "Ana Ruiz", "b")])
        XCTAssertEqual(try result.mask("Ana or Ana Ruiz?"), "Participant 1 or Participant 2?")
    }

    func testPartialNamesCanBeTurnedOff() throws {
        let result = try anonymize([("Budget 2025.pdf", "Budget 2025.pdf", "x")], partialNames: false)
        XCTAssertEqual(try result.mask("Budget in Budget 2025.pdf?"), "Budget in Participant 1?")
    }

    func testMeIsNotReplacedInProse() throws {
        let result = try anonymize([("G", "Me", "Tell me"), ("G", "Bob", "Me too")])
        XCTAssertEqual(result.context.entries.map(\.text), ["Tell me", "Me too"])
        XCTAssertEqual(result.context.entries[0].sender, "Participant 1")
        XCTAssertEqual(try result.mask("Did Bob pay me? Me?"), "Did Participant 2 pay me? Me?")
    }

    func testParticipantPseudonymWinsInAOneToOneChat() throws {
        let result = try anonymize([("Ana López", "Me", "Hi Ana López"), ("Ana López", "Ana López", "Hi")])
        XCTAssertEqual(result.context.entries[0].text, "Hi Participant 2")
        XCTAssertEqual(result.context.entries[0].conversation, "Conversation 1")
        XCTAssertEqual(try result.mask("And Ana López?"), "And Participant 2?")
        XCTAssertEqual(result.restore("Participant 2 in Conversation 1"), "Ana López in Ana López")
    }

    func testPseudonymDigitsAreNotReadAsAPhoneNumber() throws {
        let result = try anonymize([("G", "Ana", "Ana 333 123 4567")])
        XCTAssertEqual(result.context.entries[0].text, "Participant 1 <PHONE>")
    }

    func testEmailsAtTheEndOfASentenceAndContainingAName() throws {
        let result = try anonymize([("G", "Ana", "Write to ana@example.com.")])
        XCTAssertEqual(result.context.entries[0].text, "Write to <EMAIL>.")
    }

    func testDecomposedAccentsMatch() throws {
        let result = try anonymize([("G", "Ana López", "x")])
        XCTAssertEqual(
            try result.mask("Ana López?".decomposedStringWithCanonicalMapping), "Participant 1?")
    }

    func testRestoreDoesNotConfusePseudonymPrefixes() throws {
        let result = try anonymize((1...10).map { ("G", "Name\($0)", "x") })
        XCTAssertEqual(result.restore("Participant 10, Participant 1"), "Name10, Name1")
    }
}

final class SubjectTests: XCTestCase {
    func testIdentifiersShareOnePseudonym() throws {
        let result = try anonymize(
            [
                ("Ana", "+393331234567", "It's Ana L, ana@example.com."),
                ("Lease", "ana@example.com", "Call 333-123-4567 on 2026-03-31, not 020 7946 0958"),
                ("Lease", "Bob", "Ana López agreed"),
            ], subjects: ["Ana López=Ana,Ana L,ana@example.com,+39 333 123 4567"])
        XCTAssertEqual(result.context.entries.map(\.sender), ["Person 1", "Person 1", "Participant 1"])
        XCTAssertEqual(
            result.context.entries.map(\.text),
            [
                "It's Person 1, Person 1.", "Call Person 1 on 2026-03-31, not <PHONE>", "Person 1 agreed",
            ])
        XCTAssertEqual(
            try result.mask("Did Ana, López, ana@example.com or 0039 333 1234567 pay Bob?"),
            "Did Person 1, Person 1, Person 1 or Person 1 pay Participant 1?")
        XCTAssertEqual(result.restore("Person 1 paid Participant 1"), "Ana López paid Bob")
    }

    func testSubjectNeedNotBeAParticipant() throws {
        let result = try anonymize([("G", "Bob", "Carla Neri called")], subjects: ["Carla Neri"])
        XCTAssertEqual(result.context.entries[0].text, "Person 1 called")
        XCTAssertEqual(try result.mask("Who is Carla?"), "Who is Person 1?")
    }

    func testPhoneMatching() throws {
        func matches(_ a: String, _ b: String) throws -> Bool {
            try XCTUnwrap(PhoneNumber(a)).matches(try XCTUnwrap(PhoneNumber(b)))
        }
        XCTAssertTrue(try matches("+44 20 7946 0958", "020 7946 0958"))
        XCTAssertTrue(try matches("+44 (0)20 7946 0958", "+442079460958"))
        XCTAssertTrue(try matches("+39 06 1234567", "06 1234567"))
        XCTAssertFalse(try matches("+39 333 123 4567", "+44 333 123 4567"))
        XCTAssertFalse(try matches("+39 333 123 4567", "333 123 4568"))
        XCTAssertNil(PhoneNumber("Ana 3331234567"))
        XCTAssertNil(PhoneNumber("12345"))
    }

    func testKnownPhoneNextToOtherNumbers() throws {
        let result = try anonymize(
            [("G", "Bob", "2026-03-31 333 123 4567 - 12:30")], subjects: ["Ana=3331234567"])
        XCTAssertEqual(result.context.entries[0].text, "2026-03-31 Person 1 - 12:30")
    }

    func testParsing() throws {
        let subject = try AnalysisSubject(parsing: " Ana López = Ana , a=b@x.com,")
        XCTAssertEqual(subject.name, "Ana López")
        XCTAssertEqual(subject.aliases, ["Ana", "a=b@x.com"])
        for invalid in ["", "=Ana", "Ana=", "Ana= , "] {
            XCTAssertThrowsError(try AnalysisSubject(parsing: invalid), invalid)
        }
        XCTAssertThrowsError(try AnalysisSubject.parse(["Ana=Nina", "Bob=nina"]))
        XCTAssertThrowsError(try AnalysisSubject.parse(["Ana=+393331234567", "Bob=333 123 4567"]))
    }
}

final class AnalysisRunTests: XCTestCase {
    private let chat = context([("Lease", "Ana López", "I'll pay"), ("Lease", "Me", "Thanks Ana López")])

    private func run(_ question: String, dryRun: Bool = false) -> AnalysisRun {
        AnalysisRun(question: question, provider: "openai", model: "m", dryRun: dryRun)
    }

    func testProviderGetsTheMaskedQuestionAndTheAnswerIsRestored() throws {
        let stub = StubProvider()
        stub.reply = "Participant 1 will."
        let answer = try run("Will Ana pay?").output(for: chat, using: stub, warn: { _ in })
        XCTAssertEqual(stub.questions, ["Will Participant 1 pay?"])
        XCTAssertEqual(answer, "Ana López will.")
    }

    func testChunkSummaryPromptsUseTheMaskedQuestion() throws {
        let stub = StubProvider()
        let long = context((0..<6).map { _ in ("Lease", "Ana López", String(repeating: "word ", count: 1_000)) })
        let result = ConversationAnonymizer.anonymize(long)
        _ = try ConversationAnalyzer(provider: stub, maxInputTokens: 4_000)
            .answer(question: result.mask("Will Ana pay?"), about: result.context)
        XCTAssertGreaterThan(stub.questions.count, 2)
        for question in stub.questions {
            XCTAssertTrue(question.contains("Participant 1"))
            XCTAssertFalse(question.contains("Ana"))
        }
    }

    func testDryRunPrintsEverythingAndCallsNothing() throws {
        let stub = StubProvider()
        let output = try run("Will Ana pay?", dryRun: true).output(for: chat, using: stub, warn: { _ in })
        XCTAssertTrue(stub.questions.isEmpty)
        XCTAssertEqual(
            output,
            """
            Mapping (real names; never sent):
            Participant 1 = Ana López
            Participant 2 = Me
            Conversation 1 = Lease

            Size (estimated):
            about 645 tokens; the limit of m is not known, so 50,000 is assumed; set it with --max-input-tokens
            Fits in one request.

            Masked question:
            Will Participant 1 pay?

            Masked transcript:
            Conversation 1 / Participant 1: I'll pay
            Conversation 1 / Participant 2: Thanks Participant 1
            """)
    }

    func testWarnsAboutUnmappedNamesOnly() throws {
        var warnings: [String] = []
        _ = try run("What did Marco Rossi and Ana agree on?", dryRun: true)
            .output(for: chat, using: StubProvider(), warn: { warnings.append($0) })
        XCTAssertEqual(warnings.count, 1)
        XCTAssertTrue(warnings.first?.contains("'Marco Rossi'") == true)
    }

    func testWarnsAboutALowercasePartialName() throws {
        var warnings: [String] = []
        _ = try run("what did ana say?", dryRun: true)
            .output(for: chat, using: StubProvider(), warn: { warnings.append($0) })
        XCTAssertEqual(warnings.count, 1)
        XCTAssertTrue(warnings.first?.contains("'ana'") == true)
    }
}
