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

private final class RecordingProvider: ConversationAnalysisProvider {
    var requests: [(question: String, context: ConversationContext)] = []
    var reply = "ok"

    func answer(question: String, about conversation: ConversationContext) throws -> String {
        requests.append((question, conversation))
        return reply
    }
}

final class NotesTests: XCTestCase {
    private let chat: [Message] = [("G", "Bob", "Ana called"), ("G", "Me", "Thanks")]

    private func run(
        _ subjects: [AnalysisSubject], question: String = "What now?", me: String? = nil, dryRun: Bool = false
    ) -> AnalysisRun {
        AnalysisRun(question: question, subjects: subjects, provider: "openai", model: "m", dryRun: dryRun, me: me)
    }

    private func notes(
        _ subjects: [AnalysisSubject], question: String = "What now?", me: String? = nil, chat: [Message]? = nil,
        warn: (String) -> Void = { _ in }
    ) throws -> [String] {
        let provider = RecordingProvider()
        _ = try run(subjects, question: question, me: me)
            .output(for: context(chat ?? self.chat), using: provider, warn: warn)
        return try XCTUnwrap(provider.requests.first).context.notes
    }

    func testUserLine() throws {
        let line = "Participant 2 is the user who is asking the question."
        XCTAssertEqual(try notes([], me: "Me"), [line])
        XCTAssertEqual(try notes([], me: "Marco", chat: [("G", "Bob", "a"), ("G", "Marco", "b")]), [line])
        XCTAssertEqual(
            try notes([AnalysisSubject(name: "Marco Rossi", aliases: ["Me"])], me: "Me"),
            ["Person 1 is the user who is asking the question."])
        // Nothing sent by the user, or no label given.
        XCTAssertEqual(try notes([], me: "Me", chat: [("G", "Bob", "a")]), [])
        XCTAssertEqual(try notes([]), [])
    }

    func testOnlyRolesOfSubjectsThatOccurAreSent() throws {
        let subjects = [
            try AnalysisSubject(name: "Ana", role: "my\n landlord"),
            try AnalysisSubject(name: "Zoe", role: "my doctor"),
            try AnalysisSubject(name: "Carla", role: "my lawyer"),
            try AnalysisSubject(name: "Acme", kind: .entity, role: "my employer", keep: true),
            try AnalysisSubject(name: "Bob"),
        ]
        XCTAssertEqual(
            try notes(subjects, question: "Does Carla know Acme?", me: "Me"),
            [
                "Participant 1 is the user who is asking the question.", "Person 1: my landlord",
                "Person 3: my lawyer", "Acme: my employer",
            ])
    }

    func testNamesInARoleAreMasked() throws {
        let subjects = [
            try AnalysisSubject(name: "Bob", role: "López's brother, bob@example.com"),
            try AnalysisSubject(name: "Ana López", role: "my doctor"),
        ]
        // Ana López occurs in the role only, so her own role is not sent.
        XCTAssertEqual(try notes(subjects, chat: [("G", "Bob", "Hi")]), ["Person 1: Person 2's brother, <EMAIL>"])
    }

    func testRoleProblemsSayWhereTheyAre() throws {
        let messages: [Message] = [("G", "Ana López", "a"), ("G", "Ana Ruiz", "b"), ("G", "Bob", "c")]
        XCTAssertThrowsError(
            try notes([AnalysisSubject(name: "Bob", role: "Ana's brother")], chat: messages)
        ) { error in
            XCTAssertTrue(error.localizedDescription.contains("'Ana' in the role of 'Bob' matches several"))
        }
        // The role of someone absent is not sent, so it cannot fail either.
        XCTAssertNoThrow(try notes([AnalysisSubject(name: "Zoe", role: "Ana's sister")], chat: messages))

        var warnings: [String] = []
        _ = try notes(
            [AnalysisSubject(name: "Bob", role: "He is the brother of Marco Rossi")], warn: { warnings.append($0) })
        XCTAssertEqual(warnings.count, 1)
        XCTAssertTrue(warnings.first?.contains("'Marco Rossi' in the role of 'Bob'") == true, "\(warnings)")
    }

    func testPromptPutsTheNotesBeforeTheTranscript() {
        let plain = context([("G", "Bob", "Hi")])
        XCTAssertEqual(
            OpenAIAnalysisProvider.prompt(question: "Q?", about: plain.with(notes: ["A", "B"]))
                .components(separatedBy: "\n").dropFirst().joined(separator: "\n"),
            """

            Source: Test
            Conversation: Test

            Notes from the user (first person means the user):
            - A
            - B

            Transcript:
            G / Bob: Hi

            User question: Q?
            """)
        XCTAssertTrue(
            OpenAIAnalysisProvider.prompt(question: "Q?", about: plain).contains("Conversation: Test\n\nTranscript:\n"))
    }

    func testEveryRequestCarriesTheNotesWithinTheBudget() throws {
        let budget = 4_000
        let notes = ["Person 1: " + String(repeating: "é", count: 1_000)]
        let long = context((0..<30).map { _ in ("G", "Bob", String(repeating: "word ", count: 1_000)) }).with(notes: notes)
        let provider = RecordingProvider()
        // Long enough for the evidence to need condensing.
        provider.reply = String(repeating: "x", count: 1_200)
        _ = try ConversationAnalyzer(provider: provider, maxInputTokens: budget).answer(question: "Q?", about: long)

        let questions = provider.requests.map(\.question)
        XCTAssertTrue(questions.contains { $0.hasPrefix("This is part 1 of ") })
        XCTAssertTrue(questions.contains { $0.hasPrefix("Condense this evidence") })
        XCTAssertEqual(questions.last, "Q?")
        for request in provider.requests {
            XCTAssertEqual(request.context.notes, notes)
            let prompt = OpenAIAnalysisProvider.prompt(question: request.question, about: request.context)
            XCTAssertLessThanOrEqual(TokenEstimate.tokens(in: prompt), budget)
        }
    }

    func testDryRunShowsWhatTheProviderWouldReceive() throws {
        let subjects = [
            try AnalysisSubject(name: "Ana", role: "Carla's sister, works at Acme"),
            try AnalysisSubject(name: "Carla", role: "my lawyer"),
            try AnalysisSubject(name: "Acme", kind: .entity, keep: true),
            try AnalysisSubject(name: "Zoe", role: "my doctor"),
        ]
        let provider = RecordingProvider()
        _ = try run(subjects, me: "Me").output(for: context(chat), using: provider, warn: { _ in })
        let sent = try XCTUnwrap(provider.requests.first)
        XCTAssertEqual(provider.requests.count, 1)

        let report = try run(subjects, me: "Me", dryRun: true)
            .output(for: context(chat), using: provider, warn: { _ in })
        XCTAssertEqual(provider.requests.count, 1)
        XCTAssertTrue(
            report.hasSuffix(
                """
                \(try XCTUnwrap(sent.context.notesBlock))

                Masked question:
                \(sent.question)

                Masked transcript:
                \(sent.context.transcript)
                """))
        // Carla and Acme occur in a role only, and so are still part of what is sent.
        XCTAssertEqual(
            report.components(separatedBy: "\n\nSize (estimated)")[0],
            """
            Mapping (real names; never sent):
            Person 1 = Ana
            Person 2 = Carla
            Participant 1 = Bob
            Participant 2 = Me
            Conversation 1 = G

            Sent in the clear:
            Acme

            Not found in this selection:
            Zoe
            """)
    }
}
