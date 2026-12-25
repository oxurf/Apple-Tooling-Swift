import CSQLite
import XCTest

@testable import MessagesUtils

final class MessagesUtilsTests: XCTestCase {
    func testDateWindowIncludesTheWholeToDay() {
        let utc = TimeZone(secondsFromGMT: 0)!
        let day = DateInput(argument: "2026-01-05")
        let window = DateWindow(from: day, to: day, timeZone: utc)
        XCTAssertTrue(window.contains(Date(timeIntervalSince1970: 1_767_571_200)))
        XCTAssertTrue(window.contains(Date(timeIntervalSince1970: 1_767_657_599)))
        XCTAssertFalse(window.contains(Date(timeIntervalSince1970: 1_767_657_600)))
        XCTAssertFalse(window.contains(nil))
        XCTAssertTrue(DateWindow().contains(nil))
        XCTAssertNil(DateInput(argument: "yesterday"))
    }

    func testStoreLoadsAChatFromAFixtureDatabase() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("chat.db").path

        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK)
        let sql = """
            CREATE TABLE chat (chat_identifier TEXT, style INTEGER, display_name TEXT);
            CREATE TABLE handle (id TEXT);
            CREATE TABLE chat_handle_join (chat_id INTEGER, handle_id INTEGER);
            CREATE TABLE message (date INTEGER, is_from_me INTEGER, text TEXT, attributedBody BLOB, service TEXT, handle_id INTEGER, associated_message_type INTEGER, item_type INTEGER);
            CREATE TABLE chat_message_join (chat_id INTEGER, message_id INTEGER);
            CREATE TABLE attachment (transfer_name TEXT, filename TEXT);
            CREATE TABLE message_attachment_join (message_id INTEGER, attachment_id INTEGER);
            INSERT INTO chat VALUES ('+34600111222', 45, NULL);
            INSERT INTO message VALUES (1, 1, 'hello', NULL, 'iMessage', 0, 0, 0);
            INSERT INTO chat_message_join VALUES (1, 1);
            """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)

        let store = try ChatStore(path: path)
        let chats = try store.chats()
        XCTAssertEqual(chats.count, 1)
        let chat = try store.select(chats, party: "34600111222")
        let messages = try store.messages(of: chat, me: "Me")
        XCTAssertEqual(messages.map(\.text), ["hello"])
        XCTAssertEqual(messages.map(\.sender), ["Me"])
    }
}
