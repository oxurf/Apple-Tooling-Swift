import Testing

@testable import VoiceMemosUtils

@Suite("Commands")
struct CommandTests {
    private func translated(_ arguments: String...) -> [String] {
        VoiceMemosUtils.translatingLegacyFlags(arguments)
    }

    @Test func legacyFlagsBecomeTheStatsCommand() {
        #expect(translated("--search", "x", "--stats") == ["stats", "--search", "x"])
        #expect(translated("--stats", "--histogram") == ["stats", "--histogram"])
        #expect(translated("--histogram") == ["stats", "--histogram", "--no-summary"])
    }

    @Test func otherArgumentsAreLeftAlone() {
        #expect(translated("--search", "x") == ["--search", "x"])
        #expect(translated("stats", "--histogram") == ["stats", "--histogram"])
        #expect(translated() == [])
    }

    @Test func optionsThatExcludeEachOther() {
        #expect(throws: (any Error).self) { try ListCommand.parse(["-d", "--format", "json"]) }
        #expect(throws: (any Error).self) { try StatsCommand.parse(["--no-summary"]) }
        #expect(throws: (any Error).self) { try StatsCommand.parse(["--bin-minutes", "25"]) }
        #expect(throws: (any Error).self) { try ListCommand.parse(["--search", "foo bar"]) }
        #expect(throws: Never.self) { try ListCommand.parse(["--from", "2026-10-01 09:30"]) }
    }
}
