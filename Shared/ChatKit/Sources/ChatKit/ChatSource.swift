import ArgumentParser
import CLIKit
import Foundation

public struct ChatMessage {
    public let date: Date?
    public let sender: String
    /// Text for `topics` and `analyse`; empty when there is nothing to analyse.
    public let text: String
    public let attachments: String
    /// `false` for system events, which `list` and `stats` ignore.
    public let counted: Bool

    public init(date: Date?, sender: String, text: String, attachments: String = "", counted: Bool = true) {
        self.date = date
        self.sender = sender
        self.text = text
        self.attachments = attachments
        self.counted = counted
    }
}

public protocol ChatInfo {
    var title: String { get }
    var id: String { get }
    /// individual, group, …
    var type: String { get }
}

/// An open chat database.
public protocol ChatDatabase {
    associatedtype Chat: ChatInfo

    /// Most recently active first.
    func chats() throws -> [Chat]
    /// The one chat that `party` names. Throws if there is none or more than one.
    func select(_ chats: [Chat], party: String) throws -> Chat
    /// Chronological.
    func messages(of chat: Chat, me: String) throws -> [ChatMessage]
}

/// The options that say which database to read. Everything else is shared by the chat tools.
public protocol ChatSourceOptions: ParsableArguments {
    associatedtype Database: ChatDatabase

    /// The app, as named to the user and to the LLM.
    static var appName: String { get }

    func open() throws -> Database
}

/// Options shared by every subcommand of a chat tool.
public struct ChatSelection<Source: ChatSourceOptions>: ParsableArguments {
    public typealias Chat = Source.Database.Chat

    @OptionGroup public var source: Source

    // A list only to notice a repeated option: with a plain one, the last value would silently win.
    @Option(
        name: .customLong("party"),
        help: ArgumentHelp(
            "Only one chat, by name, phone number, address or chat ID. An exact match wins, otherwise a unique partial match.",
            valueName: "name"))
    var parties: [String] = []

    @OptionGroup public var dates: DateOptions

    @Option(help: ArgumentHelp("Label for your own messages.", valueName: "label"))
    public var me = "Me"

    public init() {}

    public var party: String? { parties.first }

    public func validate() throws {
        if parties.count > 1 {
            throw ValidationError("--party takes one chat. Run the command once per chat.")
        }
    }

    /// Opens a private copy of the database and applies --party.
    public func load() throws -> (database: Source.Database, chats: [Chat]) {
        let database = try source.open()
        var chats = try database.chats()
        if let party { chats = [try database.select(chats, party: party)] }
        return (database, chats)
    }

    /// The chat's messages inside the date window, chronological.
    public func messages(of chat: Chat, in database: Source.Database) throws -> [ChatMessage] {
        let window = dates.window
        return try database.messages(of: chat, me: me).filter { window.contains($0.date) }
    }

    /// For a report over the whole selection.
    func describe(_ chats: [Chat]) -> String {
        party != nil ? chats.first?.title ?? "" : "all selected chats (\(chats.count))"
    }
}

/// `--party` found no chat, or several.
public enum ChatMatch {
    /// The only match, or an error that says how to get one.
    public static func one<Chat: ChatInfo>(_ matches: [Chat], party: String, hint: String) throws -> Chat {
        if matches.count == 1 { return matches[0] }
        if matches.isEmpty {
            throw ToolError.message("no chat matches '\(party)'. Use the list command to see every chat.")
        }
        var message = "'\(party)' matches \(matches.count) chats:\n"
        for chat in matches.prefix(10) { message += "  - \(chat.title)  [\(chat.id)]\n" }
        if matches.count > 10 { message += "  ... and \(matches.count - 10) more\n" }
        throw ToolError.message(message + hint)
    }
}
