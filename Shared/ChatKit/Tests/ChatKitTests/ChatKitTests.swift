import ArgumentParser
import CLIKit
import XCTest

@testable import ChatKit

private struct FakeChat: ChatInfo {
    let title: String
    let id: String
    let type = "individual"
}

private struct FakeDatabase: ChatDatabase {
    func chats() -> [FakeChat] { [FakeChat(title: "Ana", id: "1"), FakeChat(title: "Anna", id: "2")] }
    func select(_ chats: [FakeChat], party: String) throws -> FakeChat {
        try ChatMatch.one(chats.filter { $0.title.hasPrefix(party) }, party: party, hint: "Be specific.")
    }
    func messages(of chat: FakeChat, me: String) -> [ChatMessage] {
        [1, 2].map { ChatMessage(date: Date(timeIntervalSince1970: $0 * 86_400), sender: me, text: "hi") }
    }
}

private struct FakeSource: ChatSourceOptions {
    static let appName = "Fake"
    func open() -> FakeDatabase { FakeDatabase() }
}

final class ChatKitTests: XCTestCase {
    private typealias Selection = ChatSelection<FakeSource>

    func testPartyPicksOneChatAndCannotRepeat() throws {
        XCTAssertEqual(try Selection.parse([]).load().chats.count, 2)
        XCTAssertEqual(try Selection.parse(["--party", "Ann"]).load().chats.map(\.id), ["2"])
        XCTAssertThrowsError(try Selection.parse(["--party", "a", "--party", "b"]))
    }

    func testMatchErrorsSayWhatToDo() {
        XCTAssertThrowsError(try Selection.parse(["--party", "An"]).load()) {
            XCTAssertEqual("\($0)", "'An' matches 2 chats:\n  - Ana  [1]\n  - Anna  [2]\nBe specific.")
        }
        XCTAssertThrowsError(try Selection.parse(["--party", "Bob"]).load()) {
            XCTAssertTrue("\($0)".contains("Use the list command"))
        }
    }

    func testDateWindowAndLabel() throws {
        let selection = try Selection.parse(["--date", "1970-01-02", "--utc", "--me", "Leo"])
        let (database, chats) = try selection.load()
        XCTAssertEqual(try selection.messages(of: chats[0], in: database).map(\.sender), ["Leo"])
    }

    func testCommandsParse() throws {
        XCTAssertNoThrow(try ChatTopicsCommand<FakeSource>.parse(["-n", "3"]))
        XCTAssertNoThrow(try ChatListCommand<FakeSource>.parse(["--sort", "name", "--format", "tsv"]))
        XCTAssertNoThrow(try ChatAnalyseCommand<FakeSource>.parse(["-q", "why?"]))
        XCTAssertThrowsError(try ChatAnalyseCommand<FakeSource>.parse(["why?"]))
        XCTAssertThrowsError(try ChatAnalyseCommand<FakeSource>.parse(["-q", " "]))
    }

    func testTopicTextHasNoLinks() {
        XCTAssertEqual(
            ChatTopicsCommand<FakeSource>.cleaned("see\nhttps://x.org and www.y.org now"), "see and now")
    }
}
