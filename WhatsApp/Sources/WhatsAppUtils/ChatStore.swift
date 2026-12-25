import ArgumentParser
import CSQLite
import Foundation

let appleEpoch = Date(timeIntervalSince1970: 978_307_200)
let sessionTypes = [
    0: "individual", 1: "group", 2: "broadcast", 3: "status", 4: "community",
]
let messageTypes: [Int: String] = [
    1: "Image", 2: "Video", 3: "Audio", 4: "Contact", 5: "Location",
    6: "System/group event", 7: "Link", 8: "Document", 10: "System message",
    11: "GIF", 14: "Deleted message", 15: "Sticker",
]

enum SQLiteValue {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob(Data)

    var string: String? {
        if case .text(let value) = self { return value }
        return nil
    }

    var int: Int {
        switch self {
        case .integer(let value): return Int(value)
        case .real(let value): return Int(value)
        default: return 0
        }
    }

    var double: Double? {
        switch self {
        case .integer(let value): return Double(value)
        case .real(let value): return value
        default: return nil
        }
    }
}

struct SQLiteRow {
    let values: [String: SQLiteValue]
    subscript(_ key: String) -> SQLiteValue { values[key] ?? .null }
    func text(_ key: String) -> String? { self[key].string }
    func int(_ key: String) -> Int { self[key].int }
    func double(_ key: String) -> Double? { self[key].double }
}

final class SQLiteDatabase {
    private var handle: OpaquePointer?

    init(path: URL) throws {
        let result = sqlite3_open_v2(
            path.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil)
        guard result == SQLITE_OK else {
            let reason =
                handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unable to open database"
            if let handle { sqlite3_close(handle) }
            self.handle = nil
            throw ToolError.message(reason)
        }
    }

    deinit {
        if let handle { sqlite3_close(handle) }
    }

    func rows(_ sql: String, bindings: [String] = []) throws -> [SQLiteRow] {
        guard let handle else { throw ToolError.message("database is closed") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement
        else {
            throw ToolError.message(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }

        for (index, value) in bindings.enumerated() {
            let result = value.withCString {
                sqlite3_bind_text(
                    statement, Int32(index + 1), $0, -1,
                    unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            guard result == SQLITE_OK else {
                throw ToolError.message(String(cString: sqlite3_errmsg(handle)))
            }
        }

        var resultRows: [SQLiteRow] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW else {
                throw ToolError.message(String(cString: sqlite3_errmsg(handle)))
            }

            var values: [String: SQLiteValue] = [:]
            for index in 0..<sqlite3_column_count(statement) {
                let name = String(cString: sqlite3_column_name(statement, index))
                switch sqlite3_column_type(statement, index) {
                case SQLITE_INTEGER:
                    values[name] = .integer(sqlite3_column_int64(statement, index))
                case SQLITE_FLOAT:
                    values[name] = .real(sqlite3_column_double(statement, index))
                case SQLITE_TEXT:
                    let count = Int(sqlite3_column_bytes(statement, index))
                    if let pointer = sqlite3_column_text(statement, index) {
                        values[name] = .text(
                            String(
                                decoding: UnsafeBufferPointer(start: pointer, count: count),
                                as: UTF8.self))
                    } else {
                        values[name] = .null
                    }
                case SQLITE_BLOB:
                    let count = Int(sqlite3_column_bytes(statement, index))
                    if let pointer = sqlite3_column_blob(statement, index) {
                        values[name] = .blob(Data(bytes: pointer, count: count))
                    } else {
                        values[name] = .blob(Data())
                    }
                default:
                    values[name] = .null
                }
            }
            resultRows.append(SQLiteRow(values: values))
        }
        return resultRows
    }

    func tableExists(_ name: String) throws -> Bool {
        try !rows("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", bindings: [name])
            .isEmpty
    }
}

enum ToolError: Error, CustomStringConvertible {
    case message(String)
    var description: String {
        switch self {
        case .message(let value): return value
        }
    }
}

/// Which media files `--media` copies next to the transcripts.
enum MediaMode: String {
    case off, images, all

    /// ZMESSAGETYPE values whose files get copied.
    func wants(messageType: Int) -> Bool {
        switch self {
        case .off: return false
        case .images: return messageType == 1
        case .all: return [1, 2, 3, 8, 11, 15].contains(messageType)  // image, video, audio, document, GIF, sticker
        }
    }
}

/// Where media files are looked up, and running totals for the final summary.
struct MediaExport {
    let mode: MediaMode
    /// Folders that contain WhatsApp's "Media" directory (ZMEDIALOCALPATH is relative to one of them).
    let roots: [URL]
    var copied = 0
    var reused = 0
    var missing = 0
    var failed = 0
}

func resolveDatabase(_ supplied: String?) throws -> URL {
    if let supplied {
        let url = URL(fileURLWithPath: NSString(string: supplied).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ToolError.message("file not found: \(url.path)")
        }
        return url
    }
    let home = FileManager.default.homeDirectoryForCurrentUser
    let candidates = [
        home.appendingPathComponent(
            "Library/Group Containers/group.net.whatsapp.WhatsApp.shared/ChatStorage.sqlite"),
        home.appendingPathComponent(
            "Library/Group Containers/group.net.whatsapp.WhatsApp/ChatStorage.sqlite"),
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(
            "ChatStorage.sqlite"),
    ]
    if let match = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
        return match
    }
    throw ToolError.message(
        "could not auto-detect ChatStorage.sqlite. Pass its path explicitly. "
            + "If macOS reports Operation not permitted, grant Full Disk Access to your terminal."
    )
}

func makeSnapshot(of source: URL) throws -> (URL, URL) {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        "wa_export_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let destination = directory.appendingPathComponent("ChatStorage.sqlite")
    do {
        try FileManager.default.copyItem(at: source, to: destination)
        for suffix in ["-wal", "-shm"] {
            let sidecar = URL(fileURLWithPath: source.path + suffix)
            if FileManager.default.fileExists(atPath: sidecar.path) {
                try FileManager.default.copyItem(
                    at: sidecar, to: URL(fileURLWithPath: destination.path + suffix))
            }
        }
    } catch {
        try? FileManager.default.removeItem(at: directory)
        throw error
    }
    return (directory, destination)
}

func date(_ value: Double?, utc: Bool) -> Date? {
    guard let value, value.isFinite else { return nil }
    let result = appleEpoch.addingTimeInterval(value)
    return result.timeIntervalSince1970.isFinite ? result : nil
}

func formatDate(_ value: Date?, utc: Bool) -> String {
    guard let value else { return "????-??-?? ??:??:??" }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = utc ? TimeZone(secondsFromGMT: 0) : .current
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return formatter.string(from: value)
}

func displayJID(_ jid: String?) -> String {
    guard let jid, !jid.isEmpty else { return "Unknown" }
    let components = jid.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
    let user = String(components[0])
    let server = components.count == 2 ? String(components[1]) : ""
    if ["s.whatsapp.net", "c.us"].contains(server), user.allSatisfy(\.isNumber) {
        return "+\(user)"
    }
    return user.isEmpty ? jid : user
}

func safeFilename(_ value: String, limit: Int = 80) -> String {
    let invalid = CharacterSet(charactersIn: "\0<>:\"/\\|?*").union(.controlCharacters)
    let cleaned = value.unicodeScalars.map { invalid.contains($0) ? "_" : String($0) }.joined()
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
    return String((cleaned.isEmpty ? "chat" : cleaned).prefix(limit))
}

func humanSize(_ number: Double?) -> String {
    guard var value = number, value != 0 else { return "" }
    let units = ["B", "KB", "MB", "GB"]
    var index = 0
    while value >= 1024 && index < units.count - 1 {
        value /= 1024
        index += 1
    }
    return index == 0
        ? String(format: "%.0f %@", value, units[index])
        : String(format: "%.1f %@", value, units[index])
}

/// `fileReference`, when given, replaces the default "(file: <original relative path>)" text
/// (used by `--media` to point the transcript at the copied file, or to say it is missing).
func messageBody(_ row: SQLiteRow, fileReference: String? = nil) -> String {
    let type = row.int("ZMESSAGETYPE")
    var parts: [String] = []
    if let label = messageTypes[type] {
        var extra: [String] = []
        if type == 2 || type == 3, row.double("ZMOVIEDURATION").map({ $0 != 0 }) == true {
            extra.append("\(row.double("ZMOVIEDURATION")!)s")
        }
        if let size = row.double("ZFILESIZE"), size != 0 { extra.append(humanSize(size)) }
        parts.append("[\(label)\(extra.isEmpty ? "" : ": " + extra.joined(separator: ", "))]")
    } else if type != 0 {
        parts.append("[Type \(type)]")
    }
    if type == 4, let name = row.text("ZVCARDNAME"), !name.isEmpty { parts.append(name) }
    if type == 5, let latitude = row.double("ZLATITUDE"), let longitude = row.double("ZLONGITUDE") {
        parts.append(String(format: "https://maps.google.com/?q=%.6f,%.6f", latitude, longitude))
    }
    let caption = row.text("ZTEXT").flatMap { $0.isEmpty ? nil : $0 } ?? row.text("ZTITLE")
    if let caption, !caption.isEmpty { parts.append(caption) }
    if let fileReference {
        parts.append(fileReference)
    } else if let path = row.text("ZMEDIALOCALPATH"), !path.isEmpty {
        parts.append("(file: \(path))")
    }
    if type == 6, caption == nil { parts.append("(event code \(row.int("ZGROUPEVENTTYPE")))") }
    return parts.isEmpty ? "[Empty message]" : parts.joined(separator: " ")
}

func chatTitle(_ chat: SQLiteRow, pushNames: [String: String]) -> String {
    let jid = chat.text("ZCONTACTJID") ?? ""
    return chat.text("ZPARTNERNAME").flatMap { $0.isEmpty ? nil : $0 } ?? pushNames[jid]
        ?? displayJID(jid)
}

/// Display name of whoever sent `row`. Expects the row to carry ZISFROMME, ZPUSHNAME,
/// ZMEMBERJID and ZCONTACTNAME (the last two come from the ZWAGROUPMEMBER join).
func senderName(row: SQLiteRow, chat: SQLiteRow, pushNames: [String: String], me: String)
    -> String
{
    if row.int("ZISFROMME") != 0 { return me }
    if chat.int("ZSESSIONTYPE") == 1 {
        let memberJID = row.text("ZMEMBERJID") ?? ""
        return row.text("ZCONTACTNAME").flatMap { $0.isEmpty ? nil : $0 }
            ?? row.text("ZPUSHNAME").flatMap { $0.isEmpty ? nil : $0 }
            ?? pushNames[memberJID] ?? displayJID(memberJID)
    }
    let jid = chat.text("ZCONTACTJID") ?? ""
    return chat.text("ZPARTNERNAME").flatMap { $0.isEmpty ? nil : $0 }
        ?? row.text("ZPUSHNAME").flatMap { $0.isEmpty ? nil : $0 }
        ?? pushNames[jid] ?? displayJID(jid)
}

// MARK: - --party (chat selection)

func fold(_ value: String) -> String {
    value.folding(
        options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil
    )
    .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Picks exactly one chat for `--party`. Matches the chat name, the phone number
/// (digits only, so "+34 600 11 22 33" works) or the JID. An exact match wins over a
/// partial one; if several chats still match, the user is asked to be more specific.
func selectChat(_ chats: [SQLiteRow], party: String, pushNames: [String: String]) throws
    -> SQLiteRow
{
    let needle = fold(party)
    guard !needle.isEmpty else { throw ToolError.message("--party needs a non-empty value") }
    let digits = String(party.filter(\.isNumber))
    let looksLikePhone =
        !digits.isEmpty && party.allSatisfy { $0.isNumber || " +-().".contains($0) }

    func isExact(_ chat: SQLiteRow) -> Bool {
        let jid = chat.text("ZCONTACTJID") ?? ""
        let user =
            jid.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false).first.map(
                String.init) ?? ""
        if fold(chatTitle(chat, pushNames: pushNames)) == needle || fold(jid) == needle
            || fold(user) == needle
        {
            return true
        }
        return looksLikePhone && user == digits
    }
    func isPartial(_ chat: SQLiteRow) -> Bool {
        let jid = chat.text("ZCONTACTJID") ?? ""
        if fold(chatTitle(chat, pushNames: pushNames)).contains(needle)
            || fold(jid).contains(needle)
        {
            return true
        }
        let user =
            jid.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false).first.map(
                String.init) ?? ""
        return looksLikePhone && user.contains(digits)
    }

    var matches = chats.filter(isExact)
    if matches.isEmpty { matches = chats.filter(isPartial) }

    if matches.count == 1 { return matches[0] }
    if matches.isEmpty {
        throw ToolError.message(
            "no chat matches '\(party)'. Run without --party to see every chat.")
    }
    var message = "'\(party)' matches \(matches.count) chats:\n"
    for chat in matches.prefix(10) {
        message +=
            "  - \(chatTitle(chat, pushNames: pushNames))  [\(chat.text("ZCONTACTJID") ?? "?")]\n"
    }
    if matches.count > 10 { message += "  ... and \(matches.count - 10) more\n" }
    message += "Use a longer name, the phone number, or the full JID to pick one."
    throw ToolError.message(message)
}

// MARK: - Store

struct Chat {
    let title: String
    let id: String
    let type: String
    let row: SQLiteRow
}

struct StoreOptions: ParsableArguments {
    @Option(help: "Path to ChatStorage.sqlite (auto-detected if omitted).")
    var db: String?

    @Flag(help: "Include status/broadcast pseudo-chats.")
    var includeStatus = false

    func open() throws -> ChatStore { try ChatStore(path: db, includeStatus: includeStatus) }
}

/// Reads a private snapshot of the database, removed again on deinit.
final class ChatStore {
    /// The original database (media files live next to it).
    let source: URL
    let database: SQLiteDatabase
    private(set) var pushNames: [String: String] = [:]
    private let temporaryDirectory: URL
    private let includeStatus: Bool

    init(path: String?, includeStatus: Bool = false) throws {
        source = try resolveDatabase(path)
        self.includeStatus = includeStatus
        Log.info("Reading:  \(source.path)")
        let (directory, snapshot) = try makeSnapshot(of: source)
        temporaryDirectory = directory
        database = try SQLiteDatabase(path: snapshot)
        for table in ["ZWACHATSESSION", "ZWAMESSAGE"] where try !database.tableExists(table) {
            throw ToolError.message("table \(table) not found - is this a WhatsApp ChatStorage.sqlite?")
        }
        if try database.tableExists("ZWAPROFILEPUSHNAME") {
            for row in try database.rows("SELECT ZJID, ZPUSHNAME FROM ZWAPROFILEPUSHNAME") {
                if let jid = row.text("ZJID"), let name = row.text("ZPUSHNAME") { pushNames[jid] = name }
            }
        }
    }

    deinit { try? FileManager.default.removeItem(at: temporaryDirectory) }

    func chats() throws -> [Chat] {
        var rows = try database.rows(
            """
            SELECT s.Z_PK, s.ZCONTACTJID, s.ZPARTNERNAME, s.ZSESSIONTYPE, s.ZARCHIVED
            FROM ZWACHATSESSION s
            WHERE EXISTS (SELECT 1 FROM ZWAMESSAGE m WHERE m.ZCHATSESSION = s.Z_PK)
            ORDER BY s.ZLASTMESSAGEDATE DESC
            """
        )
        if !includeStatus {
            rows.removeAll { $0.int("ZSESSIONTYPE") == 3 || $0.text("ZCONTACTJID") == "status@broadcast" }
        }
        return rows.map { row in
            let type = row.int("ZSESSIONTYPE")
            return Chat(
                title: chatTitle(row, pushNames: pushNames), id: row.text("ZCONTACTJID") ?? "",
                type: sessionTypes[type] ?? "type \(type)", row: row)
        }
    }

    func select(_ chats: [Chat], party: String) throws -> Chat {
        let row = try selectChat(chats.map(\.row), party: party, pushNames: pushNames)
        return chats.first { $0.row.int("Z_PK") == row.int("Z_PK") }!
    }

    /// Chronological.
    func messages(of chat: Chat, me: String) throws -> [ChatMessage] {
        try database.rows(
            """
            SELECT m.ZMESSAGEDATE, m.ZISFROMME, m.ZMESSAGETYPE, m.ZPUSHNAME, m.ZTEXT,
                   gm.ZMEMBERJID, gm.ZCONTACTNAME
            FROM ZWAMESSAGE m
            LEFT JOIN ZWAGROUPMEMBER gm ON gm.Z_PK = m.ZGROUPMEMBER
            WHERE m.ZCHATSESSION = ?
            ORDER BY m.ZMESSAGEDATE, m.Z_PK
            """,
            bindings: [String(chat.row.int("Z_PK"))]
        ).map { row in
            let type = row.int("ZMESSAGETYPE")
            return ChatMessage(
                date: date(row.double("ZMESSAGEDATE"), utc: false),
                sender: senderName(row: row, chat: chat.row, pushNames: pushNames, me: me),
                text: type == 0 ? (row.text("ZTEXT") ?? "") : "",
                counted: ![6, 10].contains(type))
        }
    }
}
