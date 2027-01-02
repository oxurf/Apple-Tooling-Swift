import CSQLite
import XCTest

@testable import SafariUtils

final class BackupTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        // "/private" because Foundation drops that prefix only from paths that exist, so a path
        // recorded before the backup is written must still match afterwards.
        root = URL(fileURLWithPath: "/private" + FileManager.default.temporaryDirectory.path)
            .appendingPathComponent("safari-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        execute("CREATE TABLE tabs (title TEXT); INSERT INTO tabs VALUES ('one')")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func execute(_ sql: String) {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(root.appendingPathComponent("source.db").path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
    }

    /// Returns the last line logged.
    @discardableResult
    private func backUp(to directory: String, force: Bool = false) throws -> String? {
        var lines: [String] = []
        try Backup(
            source: root.appendingPathComponent("source.db"),
            backupDirectory: root.appendingPathComponent(directory),
            snapshotDirectory: root.appendingPathComponent("snapshot"), force: force,
            log: { lines.append($0) }
        ).run()
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup(in: directory).path))
        return lines.last
    }

    private func backup(in directory: String) -> URL {
        root.appendingPathComponent(directory).appendingPathComponent("SafariTabs.db")
    }

    func testSkipsOnlyWhenNothingChanged() throws {
        XCTAssertEqual(try backUp(to: "a"), "Backup updated")
        XCTAssertEqual(try backUp(to: "a"), "No changes since last backup")
        XCTAssertEqual(try backUp(to: "a", force: true), "Backup updated")
        execute("INSERT INTO tabs VALUES ('two')")
        XCTAssertEqual(try backUp(to: "a"), "Backup updated")
    }

    func testAnotherOrDeletedBackupIsWrittenAgain() throws {
        try backUp(to: "a")
        XCTAssertEqual(try backUp(to: "b"), "Backup updated")
        XCTAssertEqual(try backUp(to: "a"), "Backup updated")
        try FileManager.default.removeItem(at: backup(in: "a"))
        XCTAssertEqual(try backUp(to: "a"), "Backup updated")
    }

    /// Written by earlier versions, which did not record where the backup went.
    func testAHashWithoutADestinationIsNotTrusted() throws {
        try backUp(to: "a")
        let state = root.appendingPathComponent("snapshot/content.sha")
        let hash = try String(contentsOf: state, encoding: .utf8).split(separator: "\n")[0]
        try (hash + "\n").write(to: state, atomically: true, encoding: .utf8)
        XCTAssertEqual(try backUp(to: "a"), "Backup updated")
    }

    func testFormerOptionName() throws {
        XCTAssertEqual(try BackupCommand.parse(["--database=/x"]).database, "/x")
        XCTAssertEqual(try BackupCommand.parse(["--db", "/x"]).database, "/x")
    }
}
