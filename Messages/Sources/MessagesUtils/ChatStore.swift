import ArgumentParser
import CSQLite
import Foundation

let appleEpochSeconds = 978_307_200.0

func makeTimestampFormatter(utc: Bool) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = utc ? (TimeZone(secondsFromGMT: 0) ?? .current) : .current
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f
}

let localTimestampFormatter = makeTimestampFormatter(utc: false)
let utcTimestampFormatter = makeTimestampFormatter(utc: true)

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
    var integer: Int64? {
        if case .integer(let value) = self { return value }
        if case .real(let value) = self { return Int64(exactly: value) }
        return nil
    }
    var number: Double? {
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

    func rows(_ sql: String, bindings: [SQLiteValue] = []) throws -> [SQLiteRow] {
        guard let handle else { throw ToolError.message("database is closed") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement
        else {
            throw ToolError.message(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }
        for (offset, value) in bindings.enumerated() {
            let index = Int32(offset + 1)
            let result: Int32
            switch value {
            case .null:
                result = sqlite3_bind_null(statement, index)
            case .integer(let number):
                result = sqlite3_bind_int64(statement, index, number)
            case .real(let number):
                result = sqlite3_bind_double(statement, index, number)
            case .text(let string):
                result = string.withCString {
                    sqlite3_bind_text(
                        statement, index, $0, -1,
                        unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                }
            case .blob(let data):
                result = data.withUnsafeBytes { bytes in
                    sqlite3_bind_blob(
                        statement, index, bytes.baseAddress, Int32(data.count),
                        unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                }
            }
            guard result == SQLITE_OK else {
                throw ToolError.message(String(cString: sqlite3_errmsg(handle)))
            }
        }

        // Read column metadata once per statement, not once per cell.
        let columnCount = sqlite3_column_count(statement)
        let columnNames = (0..<columnCount).map {
            String(cString: sqlite3_column_name(statement, $0))
        }

        var resultRows: [SQLiteRow] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW else {
                throw ToolError.message(String(cString: sqlite3_errmsg(handle)))
            }
            var values: [String: SQLiteValue] = [:]
            for index in 0..<columnCount {
                let name = columnNames[Int(index)]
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
        try !rows(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
            bindings: [.text(name)]
        ).isEmpty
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

func fold(_ value: String) -> String {
    value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

func expandedURL(_ path: String) -> URL {
    URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
}

func resolveDatabase(_ supplied: String?) throws -> URL {
    if let supplied {
        let url = expandedURL(supplied)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ToolError.message("Database not found: \(url.path)")
        }
        return url
    }
    let home = FileManager.default.homeDirectoryForCurrentUser
    let candidates = [
        home.appendingPathComponent("Library/Messages/chat.db"),
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("chat.db"),
    ]
    if let match = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
        return match
    }
    throw ToolError.message(
        "could not auto-detect chat.db. Pass its path explicitly. "
            + "If macOS reports Operation not permitted, grant Full Disk Access to your terminal."
    )
}

func makeSnapshot(of source: URL, in directory: URL) throws -> URL {
    let destination = directory.appendingPathComponent("chat.db")
    for suffix in ["", "-wal", "-shm"] {
        let sourceFile = URL(fileURLWithPath: source.path + suffix)
        if FileManager.default.fileExists(atPath: sourceFile.path) {
            try FileManager.default.copyItem(
                at: sourceFile,
                to: URL(fileURLWithPath: destination.path + suffix)
            )
        }
    }
    return destination
}

func dateFromAppleTimestamp(_ value: Double?) -> Date? {
    guard let value, value.isFinite else { return nil }
    let seconds = abs(value) > 1e11 ? value / 1e9 : value
    let result = seconds + appleEpochSeconds
    guard result.isFinite else { return nil }
    return Date(timeIntervalSince1970: result)
}

func decodeAttributedBody(_ value: SQLiteValue) -> String? {
    guard case .blob(let blob) = value, !blob.isEmpty,
        let marker = blob.range(of: Data("NSString".utf8))
    else { return nil }

    // Array indices always start at 0, unlike Data slices.
    let bytes = Array(blob[marker.upperBound...])
    var offset = 5  // skip the 5 header bytes after "NSString"
    guard bytes.count > offset else { return nil }

    let first = bytes[offset]
    let length: Int
    if first == 0x81 {
        guard bytes.count >= offset + 3 else { return nil }
        length = Int(UInt16(bytes[offset + 1]) | UInt16(bytes[offset + 2]) << 8)
        offset += 3
    } else if first == 0x82 {
        guard bytes.count >= offset + 5 else { return nil }
        length = Int(
            UInt32(bytes[offset + 1])
                | UInt32(bytes[offset + 2]) << 8
                | UInt32(bytes[offset + 3]) << 16
                | UInt32(bytes[offset + 4]) << 24)
        offset += 5
    } else {
        length = Int(first)
        offset += 1
    }

    guard length >= 0, length <= bytes.count - offset else { return nil }
    return String(decoding: bytes[offset..<offset + length], as: UTF8.self)
}

func safeFilename(_ value: String, maximumLength: Int = 120) -> String {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".+@-"))
    let result = value.unicodeScalars.map { allowed.contains($0) ? String($0) : "_" }.joined()
        .trimmingCharacters(in: CharacterSet(charactersIn: "_."))
    return String((result.isEmpty ? "unknown" : result).prefix(maximumLength))
}

func formatDate(_ date: Date?, utc: Bool) -> String {
    guard let date else { return "unknown-time" }
    return (utc ? utcTimestampFormatter : localTimestampFormatter).string(from: date)
}

// MARK: - Conversations and messages

/// One conversation = every `chat` row sharing a chat_identifier (e.g. the iMessage and SMS
/// threads with the same number are merged), exactly as the original exporter did.
struct Conversation {
    let identifier: String
    let title: String          // group name when set, otherwise the identifier (number / e-mail)
    let isGroup: Bool
    let chatIDs: [Int64]
    let participants: [String] // handle ids (numbers / e-mails), sorted
}

func loadConversations(_ database: SQLiteDatabase) throws -> [Conversation] {
    var participantsByChat: [Int64: [String]] = [:]
    let participantRows = try database.rows(
        """
        SELECT chj.chat_id AS chat_id, h.id AS handle
        FROM chat_handle_join chj
        JOIN handle h ON h.ROWID = chj.handle_id
        """
    )
    for row in participantRows {
        if let chatID = row["chat_id"].integer, let handle = row["handle"].string {
            participantsByChat[chatID, default: []].append(handle)
        }
    }

    // Only conversations that have messages, most recently active first.
    let rows = try database.rows(
        """
        SELECT c.chat_identifier AS chat_identifier, MAX(c.style) AS style,
               MAX(c.display_name) AS display_name, group_concat(c.ROWID, ',') AS chat_ids,
               MAX((SELECT MAX(m.date)
                      FROM chat_message_join cmj
                      JOIN message m ON m.ROWID = cmj.message_id
                     WHERE cmj.chat_id = c.ROWID)) AS last_date
        FROM chat c
        GROUP BY c.chat_identifier
        HAVING last_date IS NOT NULL
        ORDER BY last_date DESC
        """
    )

    var result: [Conversation] = []
    for row in rows {
        guard let identifier = row["chat_identifier"].string,
            let idsCSV = row["chat_ids"].string
        else { continue }
        let ids = idsCSV.split(separator: ",").compactMap { Int64($0) }
        guard !ids.isEmpty else { continue }
        var participants = Set<String>()
        for id in ids { for handle in participantsByChat[id] ?? [] { participants.insert(handle) } }
        let sortedParticipants = participants.sorted()
        let name = row["display_name"].string.flatMap { $0.isEmpty ? nil : $0 }
        result.append(
            Conversation(
                identifier: identifier,
                title: name ?? identifier,
                isGroup: row["style"].integer == 43 || sortedParticipants.count > 1,
                chatIDs: ids,
                participants: sortedParticipants
            ))
    }
    return result
}

/// Messages of a conversation in chronological order. Tapbacks/reactions and group events are
/// left out, as are messages with neither text nor attachments (same rules as the export).
func fetchMessages(
    database: SQLiteDatabase, conversation: Conversation, me: String
) throws -> [ChatMessage] {
    let placeholders = Array(repeating: "?", count: conversation.chatIDs.count).joined(separator: ",")
    let rows = try database.rows(
        """
        SELECT m.ROWID AS message_id, m.date, m.is_from_me, m.text, m.attributedBody,
               m.service, h.id AS sender_id,
               (SELECT group_concat(COALESCE(a.transfer_name, a.filename), '; ')
                  FROM message_attachment_join maj
                  JOIN attachment a ON a.ROWID = maj.attachment_id
                 WHERE maj.message_id = m.ROWID) AS attachments
        FROM message m
        JOIN chat_message_join cmj ON cmj.message_id = m.ROWID
        LEFT JOIN handle h ON h.ROWID = m.handle_id
        WHERE cmj.chat_id IN (\(placeholders))
          AND COALESCE(m.associated_message_type, 0) = 0
          AND COALESCE(m.item_type, 0) = 0
        ORDER BY m.date ASC, m.ROWID ASC
        """,
        bindings: conversation.chatIDs.map { SQLiteValue.integer($0) }
    )

    var seen = Set<Int64>()
    var messages: [ChatMessage] = []
    messages.reserveCapacity(rows.count)
    for row in rows {
        guard let rowID = row["message_id"].integer, seen.insert(rowID).inserted else { continue }
        let content = row["text"].string ?? decodeAttributedBody(row["attributedBody"]) ?? ""
        let text = content.replacingOccurrences(of: "\u{fffc}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = row["attachments"].string ?? ""
        if text.isEmpty && attachments.isEmpty { continue }
        let sender = row["is_from_me"].integer == 1 ? me : (row["sender_id"].string ?? conversation.identifier)
        messages.append(
            ChatMessage(
                date: dateFromAppleTimestamp(row["date"].number),
                sender: sender, text: text, attachments: attachments))
    }
    return messages
}

// MARK: - --party (conversation selection)

/// Picks exactly one conversation for `--party`. Matches the title (group name), the identifier
/// (number / e-mail / chat id) or, digits only, the phone number ("+39 333 123 4567" works).
/// An exact match wins; otherwise a partial match is accepted if it is unambiguous (partial
/// matching also looks at the participants of group chats).
func selectConversation(_ conversations: [Conversation], party: String) throws -> Conversation {
    let needle = fold(party)
    guard !needle.isEmpty else { throw ToolError.message("--party needs a non-empty value") }
    let phoneCharacters = " +-()."
    let digits = String(party.filter(\.isNumber))
    let looksLikePhone = !digits.isEmpty && party.allSatisfy { $0.isNumber || phoneCharacters.contains($0) }

    // Digits of a value that is a phone number (so e-mails and "chat123..." ids are not treated as one).
    func phoneDigits(_ value: String) -> String? {
        guard value.allSatisfy({ $0.isNumber || phoneCharacters.contains($0) }) else { return nil }
        let result = String(value.filter(\.isNumber))
        return result.isEmpty ? nil : result
    }
    func isExact(_ conversation: Conversation) -> Bool {
        if fold(conversation.title) == needle || fold(conversation.identifier) == needle { return true }
        return looksLikePhone && phoneDigits(conversation.identifier) == digits
    }
    func isPartial(_ conversation: Conversation) -> Bool {
        if fold(conversation.title).contains(needle) || fold(conversation.identifier).contains(needle) {
            return true
        }
        for participant in conversation.participants where fold(participant).contains(needle) { return true }
        guard looksLikePhone else { return false }
        if let value = phoneDigits(conversation.identifier), value.contains(digits) { return true }
        for participant in conversation.participants {
            if let value = phoneDigits(participant), value.contains(digits) { return true }
        }
        return false
    }

    var matches = conversations.filter(isExact)
    if matches.isEmpty { matches = conversations.filter(isPartial) }

    if matches.count == 1 { return matches[0] }
    if matches.isEmpty {
        throw ToolError.message("no chat matches '\(party)'. Run without --party to see every chat.")
    }
    var message = "'\(party)' matches \(matches.count) chats:\n"
    for conversation in matches.prefix(10) {
        message += "  - \(conversation.title)  [\(conversation.identifier)]\n"
    }
    if matches.count > 10 { message += "  ... and \(matches.count - 10) more\n" }
    message += "Use a longer name, the phone number, the e-mail address or the full chat identifier to pick one."
    throw ToolError.message(message)
}

// MARK: - Store

typealias Chat = Conversation

extension Conversation {
    var id: String { identifier }
    var type: String { isGroup ? "group" : "one-to-one" }
}

struct StoreOptions: ParsableArguments {
    @Option(help: "Path to chat.db (auto-detected if omitted).")
    var db: String?

    func open() throws -> ChatStore { try ChatStore(path: db) }
}

/// Reads a private snapshot of the database, removed again on deinit.
final class ChatStore {
    let database: SQLiteDatabase
    private let temporaryDirectory: URL

    init(path: String?) throws {
        let source = try resolveDatabase(path)
        Log.info("Reading:  \(source.path)")
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("messages_export_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        let snapshot: URL
        do {
            snapshot = try makeSnapshot(of: source, in: temporaryDirectory)
        } catch {
            throw ToolError.message(
                "Unable to copy chat.db. Grant Full Disk Access to your terminal and retry. \(error)")
        }
        database = try SQLiteDatabase(path: snapshot)
        for table in ["chat", "message"] where try !database.tableExists(table) {
            throw ToolError.message("table \(table) not found - is this a Messages chat.db?")
        }
    }

    deinit { try? FileManager.default.removeItem(at: temporaryDirectory) }

    func chats() throws -> [Chat] { try loadConversations(database) }

    func select(_ chats: [Chat], party: String) throws -> Chat {
        try selectConversation(chats, party: party)
    }

    /// Chronological.
    func messages(of chat: Chat, me: String) throws -> [ChatMessage] {
        try fetchMessages(database: database, conversation: chat, me: me)
    }
}
