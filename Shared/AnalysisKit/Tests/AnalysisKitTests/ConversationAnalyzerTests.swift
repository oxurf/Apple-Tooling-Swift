import XCTest

@testable import AnalysisKit

private typealias Stage = ConversationContext.Stage

private final class StagedProvider: ConversationAnalysisProvider {
    var maxInputTokens: Int?
    var requests: [(question: String, context: ConversationContext)] = []
    var reply: (Stage, Int) -> String = { _, _ in "ok" }

    func answer(question: String, about conversation: ConversationContext) throws -> String {
        requests.append((question, conversation))
        return reply(conversation.stage, requests.count)
    }

    var stages: [Stage] { requests.map(\.context.stage) }
}

/// About `tokens` tokens of text.
private func words(_ tokens: Int) -> String { String(repeating: "word ", count: tokens) }

private func entry(_ conversation: String, _ timestamp: String?, _ text: String) -> ConversationEntry {
    ConversationEntry(timestamp: timestamp, conversation: conversation, sender: "Bob", text: text)
}

private func context(_ entries: [ConversationEntry]) -> ConversationContext {
    ConversationContext(sourceName: "Test", conversationName: "Test", entries: entries)
}

final class ConversationAnalyzerTests: XCTestCase {
    private func parts(_ entries: [ConversationEntry], limit: Int = 4_000) throws -> [[ConversationEntry]] {
        try ConversationAnalyzer(provider: StagedProvider(), maxInputTokens: limit)
            .plan(question: "Q?", about: context(entries)).parts
    }

    func testFitsInOneRequest() throws {
        let provider = StagedProvider()
        let whole = context([entry("A", "2026-03-01 09:00:00", words(2_000))])
        XCTAssertEqual(try ConversationAnalyzer(provider: provider, maxInputTokens: 4_000).answer(question: "Q?", about: whole), "ok")
        XCTAssertEqual(provider.stages, [.answer])
        XCTAssertEqual(provider.requests[0].question, "Q?")
        XCTAssertEqual(provider.requests[0].context.transcript, whole.transcript)
    }

    func testSplitsBetweenConversationsFirst() throws {
        // By size alone, B would start in the first part.
        let entries = ["A", "B", "C"].flatMap { name in
            (1...3).map { entry(name, "2026-03-0\($0) 09:00:00", words(500)) }
        }
        XCTAssertEqual(try parts(entries).map { Set($0.map(\.conversation)) }, [["A"], ["B"], ["C"]])
    }

    func testSplitsALargeConversationBetweenDays() throws {
        // By size alone, the third day would start in the first part.
        let entries = (1...4).flatMap { day in
            (1...3).map { entry("A", "2026-03-0\(day) 0\($0):00:00", words(400)) }
        }
        XCTAssertEqual(
            try parts(entries).map { Set($0.map { String($0.timestamp!.prefix(10)) }) },
            [["2026-03-01", "2026-03-02"], ["2026-03-03", "2026-03-04"]])
    }

    func testSplitsALargeDayBetweenEntriesAndKeepsTheOrder() throws {
        let entries = (0..<30).map { entry("A", "2026-03-01 09:00:\($0)", "\($0) " + words(300)) }
        let result = try parts(entries)
        XCTAssertGreaterThan(result.count, 2)
        XCTAssertEqual(result.flatMap { $0 }.map(\.line), entries.map(\.line))
    }

    func testCutsAnEntryThatIsTooLargeBetweenWordsWithoutLosingText() throws {
        let odd = String(repeating: "😂❤️👩‍👩‍👧 ÀÈÌ  ---\n\t", count: 600)
        for text in [words(10_000), String(repeating: "x", count: 60_000), String(repeating: "7", count: 40_000), odd] {
            let result = try parts([entry("A", "2026-03-01 09:00:00", text)])
            XCTAssertGreaterThan(result.count, 1)
            XCTAssertEqual(result.flatMap { $0 }.map(\.text).joined(), text)
            XCTAssertTrue(result.flatMap { $0 }.allSatisfy { $0.timestamp == "2026-03-01 09:00:00" && $0.sender == "Bob" })
        }
        let first = try XCTUnwrap(parts([entry("A", nil, words(10_000))]).first?.last)
        XCTAssertTrue(first.text.hasSuffix("word "))
    }

    func testAnswersFromTheEvidenceOfEachPart() throws {
        let provider = StagedProvider()
        provider.reply = { stage, request in
            stage == .answerFromEvidence ? "done" : request == 2 ? "No relevant evidence." : "- fact \(request)"
        }
        let long = context(["A", "B", "C"].map { entry($0, "2026-03-01 09:00:00", words(2_000)) })
        var progress: [String] = []
        let answer = try ConversationAnalyzer(provider: provider, maxInputTokens: 4_000, progress: { progress.append($0) })
            .answer(question: "Who paid?", about: long)

        XCTAssertEqual(answer, "done")
        XCTAssertEqual(provider.stages, [.extract, .extract, .extract, .answerFromEvidence])
        XCTAssertEqual(progress.count, 4)
        XCTAssertTrue(provider.requests[1].question.hasPrefix("This is part 2 of 3 "))
        XCTAssertTrue(provider.requests[1].question.hasSuffix("The question is: Who paid?"))
        // Part 2 had nothing to add.
        let last = try XCTUnwrap(provider.requests.last)
        XCTAssertEqual(last.question, "Who paid?")
        XCTAssertEqual(
            last.context.transcript, "Evidence / Part 1 of 3: \n- fact 1\nEvidence / Part 3 of 3: \n- fact 3")
    }

    func testSaysSoWhenNoPartHasEvidence() throws {
        let provider = StagedProvider()
        provider.reply = { _, _ in "NO RELEVANT EVIDENCE" }
        let long = context([entry("A", nil, words(6_000))])
        _ = try ConversationAnalyzer(provider: provider, maxInputTokens: 4_000).answer(question: "Q?", about: long)
        let last = try XCTUnwrap(provider.requests.last).context
        XCTAssertEqual(last.stage, .answerFromEvidence)
        XCTAssertTrue(last.transcript.contains("No part of the transcript contains relevant evidence."))
    }

    func testStopsIfTheEvidenceDoesNotGetShorter() {
        let provider = StagedProvider()
        provider.reply = { stage, _ in words(stage == .extract ? 2_000 : 5_000) }
        let long = context((0..<4).map { entry("\($0)", nil, words(2_000)) })
        XCTAssertThrowsError(
            try ConversationAnalyzer(provider: provider, maxInputTokens: 4_000).answer(question: "Q?", about: long)
        ) { XCTAssertTrue($0.localizedDescription.contains("could not condense")) }
    }

    func testLargeConversationIsPlannedQuickly() throws {
        let entries = (0..<60_000).map { entry("A", "2026-03-01 09:00:00", "message \($0)") }
        let start = Date()
        XCTAssertGreaterThan(try parts(entries, limit: 272_000).count, 1)
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }

    func testPromptOfEachStage() {
        let plain = context([entry("A", nil, "Hi")])
        func prompt(_ stage: Stage) -> String {
            OpenAIAnalysisProvider.prompt(question: "Q?", about: plain.with(entries: plain.entries, stage: stage))
        }
        for (stage, body, last) in [
            (Stage.answer, "Transcript", "User question"), (.extract, "Transcript", "Task"),
            (.condense, "Evidence", "Task"), (.answerFromEvidence, "Evidence", "User question"),
        ] {
            XCTAssertTrue(prompt(stage).hasSuffix("\n\(body):\nA / Bob: Hi\n\n\(last): Q?"), prompt(stage))
            // The fixed text must fit in the room reserved for it.
            XCTAssertLessThan(TokenEstimate.tokens(in: prompt(stage)), 400)
        }
    }
}

final class InputLimitTests: XCTestCase {
    private let long = context((1...4).map { entry("\($0)", nil, words(2_000)) })

    private func run(limit: Int? = nil, chunking: Bool = true, dryRun: Bool = false) -> AnalysisRun {
        AnalysisRun(
            question: "Q?", provider: "openai", model: "m", dryRun: dryRun, maxInputTokens: limit, chunking: chunking)
    }

    func testTheModelLimitDecidesAndTheOptionOverridesIt() throws {
        // (model's limit, --max-input-tokens, is split)
        for (model, option, isSplit) in [
            (nil, nil, false), (4_000, nil, true), (nil, 4_000, true), (4_000, 50_000, false), (50_000, 4_000, true),
        ] as [(Int?, Int?, Bool)] {
            let provider = StagedProvider()
            provider.maxInputTokens = model
            var warnings: [String] = []
            _ = try run(limit: option).output(for: long, using: provider, warn: { warnings.append($0) })
            XCTAssertEqual(provider.requests.count > 1, isSplit, "\(model as Any) \(option as Any)")
            XCTAssertEqual(warnings.count, isSplit ? 1 : 0)
            XCTAssertEqual(warnings.first?.contains("split into 4 parts"), isSplit ? true : nil, "\(warnings)")
        }
    }

    func testNoChunkingStopsBeforeAnyRequest() throws {
        let provider = StagedProvider()
        XCTAssertThrowsError(
            try run(limit: 4_000, chunking: false).output(for: long, using: provider, warn: { _ in })
        ) { XCTAssertTrue($0.localizedDescription.contains("--no-chunking is set")) }
        XCTAssertTrue(provider.requests.isEmpty)
        XCTAssertNoThrow(try run(chunking: false).output(for: long, using: provider, warn: { _ in }))
    }

    func testDryRunShowsTheSplit() throws {
        let provider = StagedProvider()
        let split = try run(limit: 4_000, dryRun: true).output(for: long, using: provider, warn: { _ in })
        XCTAssertTrue(split.contains("the limit set with --max-input-tokens is 4,000\nWould be split into 4 parts and take at least 5 requests."), split)
        let stopped = try run(limit: 4_000, chunking: false, dryRun: true).output(for: long, using: provider, warn: { _ in })
        XCTAssertTrue(stopped.contains("--no-chunking would stop"))
        XCTAssertTrue(provider.requests.isEmpty)
    }

    func testModelLimits() {
        XCTAssertEqual(OpenAIAnalysisProvider(model: "gpt-5.4-mini").maxInputTokens, 272_000)
        XCTAssertEqual(OpenAIAnalysisProvider(model: "GPT-5.4-mini-2026-03-17").maxInputTokens, 272_000)
        XCTAssertEqual(OpenAIAnalysisProvider(model: "gpt-4.1").maxInputTokens, 1_014_808)
        XCTAssertNil(OpenAIAnalysisProvider(model: "gpt-5.4-other").maxInputTokens)
    }

    func testOptions() throws {
        let options = try InputLimitOptions.parse(["--max-input-tokens", "30000", "--no-chunking"])
        XCTAssertEqual(options.maxInputTokens, 30_000)
        XCTAssertTrue(options.noChunking)
        XCTAssertNil(try InputLimitOptions.parse([]).maxInputTokens)
        for invalid in ["3999", "0", "-1", "many"] {
            XCTAssertThrowsError(try InputLimitOptions.parse(["--max-input-tokens", invalid]), invalid)
        }
    }

    /// Real counts from OpenAI's `o200k_base`. Too low an estimate would exceed a model's limit.
    func testEstimateIsNotBelowTheRealCount() {
        for (text, real) in [
            ("[2026-03-01 09:30:12] Conversation 1 / Participant 2: ok, a domani", 27),
            ("Ciao, domani porto io il bambino a scuola alle otto e mezza perché tu hai l'appuntamento dal dottore.", 29),
            ("Il ricorrente, rappresentato e difeso dall'avvocato, chiede l'affidamento condiviso ex art. 337-ter c.c., con collocamento prevalente.", 39),
            ("Tomorrow I will take the child to school at half past eight because you have an appointment with the doctor.", 21),
            ("TRIBUNALE ORDINARIO DI FORLI SEZIONE CIVILE RICORSO", 19),
            ("12,345.67 EUR | IT1234567890 | 2026-12-25", 20),
        ] {
            let estimate = TokenEstimate.tokens(in: text)
            XCTAssertGreaterThanOrEqual(estimate, real, text)
            XCTAssertLessThan(Double(estimate), Double(real) * 1.8, text)
        }
        XCTAssertEqual(TokenEstimate.tokens(in: ""), 0)
    }
}

final class OpenAIErrorTests: XCTestCase {
    private final class StubProtocol: URLProtocol {
        nonisolated(unsafe) static var body = ""
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let response = HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    func testSuggestsALowerLimitWhenTheRequestIsTooLarge() {
        let previous = ProcessInfo.processInfo.environment["OPENAI_API_KEY"]
        setenv("OPENAI_API_KEY", "test", 1)
        defer { if let previous { setenv("OPENAI_API_KEY", previous, 1) } else { unsetenv("OPENAI_API_KEY") } }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        let provider = OpenAIAnalysisProvider(model: "m", session: URLSession(configuration: configuration))

        for (fields, hasHint) in [
            (#""code": "context_length_exceeded", "type": "invalid_request_error""#, true),
            (#""code": "rate_limit_exceeded", "type": "tokens""#, true),
            (#""code": null, "type": "invalid_request_error""#, false),
        ] {
            StubProtocol.body = #"{"error": {"message": "Nope.", \#(fields)}}"#
            XCTAssertThrowsError(try provider.answer(question: "Q?", about: context([]))) {
                XCTAssertTrue($0.localizedDescription.contains("Nope."), $0.localizedDescription)
                XCTAssertEqual($0.localizedDescription.contains("--max-input-tokens"), hasHint)
            }
        }
    }
}
