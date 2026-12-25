import CSQLite
import XCTest

@testable import WhatsAppUtils

final class WhatsAppUtilsTests: XCTestCase {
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
        let path = directory.appendingPathComponent("ChatStorage.sqlite").path

        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK)
        let sql = """
            CREATE TABLE ZWACHATSESSION (Z_PK INTEGER, ZCONTACTJID TEXT, ZPARTNERNAME TEXT, ZSESSIONTYPE INTEGER, ZARCHIVED INTEGER, ZLASTMESSAGEDATE REAL);
            CREATE TABLE ZWAMESSAGE (Z_PK INTEGER, ZCHATSESSION INTEGER, ZMESSAGEDATE REAL, ZISFROMME INTEGER, ZMESSAGETYPE INTEGER, ZPUSHNAME TEXT, ZTEXT TEXT, ZGROUPMEMBER INTEGER);
            CREATE TABLE ZWAGROUPMEMBER (Z_PK INTEGER, ZMEMBERJID TEXT, ZCONTACTNAME TEXT);
            INSERT INTO ZWACHATSESSION VALUES (1, '34600111222@s.whatsapp.net', 'Ana', 0, 0, 1);
            INSERT INTO ZWAMESSAGE VALUES (1, 1, 1, 1, 0, NULL, 'hello', NULL);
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
