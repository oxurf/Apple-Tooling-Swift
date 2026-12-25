import ArgumentParser
import Foundation

struct ExportCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "export", abstract: "Export conversations to one text file per chat.")

    @OptionGroup var selection: SelectionOptions

    @Option(name: .shortAndLong, help: "Output directory.")
    var output = "messages_export"

    @Flag(help: "Oldest message first (default: newest first).")
    var oldestFirst = false

    func run() throws {
        let (store, chats) = try selection.load()
        let output = expandedURL(self.output)
        let (files, messages) = try exportConversations(
            store: store, conversations: chats, output: output,
            selection: selection, oldestFirst: oldestFirst)
        print("Wrote \(files) conversation file(s), \(messages) messages -> \(output.standardizedFileURL.path)")
    }
}

func exportLine(_ message: ChatMessage, utc: Bool) -> String {
    var parts: [String] = []
    if !message.text.isEmpty { parts.append(message.text) }
    if !message.attachments.isEmpty { parts.append("[attachment: \(message.attachments)]") }
    let prefix = "[\(formatDate(message.date, utc: utc))] \(message.sender): "
    let indent = String(repeating: " ", count: prefix.count)
    return prefix + parts.joined(separator: "\n").replacingOccurrences(of: "\n", with: "\n" + indent)
}

func exportConversations(
    store: ChatStore,
    conversations: [Conversation],
    output: URL,
    selection: SelectionOptions,
    oldestFirst: Bool
) throws -> (Int, Int) {
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    var usedNames = Set<String>()
    var filesWritten = 0
    var totalMessages = 0

    for conversation in conversations {
        var messages = try selection.messages(of: conversation, in: store)
        guard !messages.isEmpty else { continue }
        // The query is chronological; newest-first (the default) just reverses it.
        if !oldestFirst { messages.reverse() }
        let lines = messages.map { exportLine($0, utc: selection.utc) }

        let base =
            conversation.isGroup
            ? "group_\(safeFilename(conversation.title))" : safeFilename(conversation.identifier)
        var filename = base
        var suffix = 2
        while usedNames.contains(filename.lowercased()) {
            filename = "\(base)_\(suffix)"
            suffix += 1
        }
        usedNames.insert(filename.lowercased())

        let header = [
            "Conversation: \(conversation.title)",
            "Type:         \(conversation.isGroup ? "group" : "one-to-one")",
            "Participants: \(selection.me), "
                + (conversation.participants.isEmpty
                    ? conversation.identifier : conversation.participants.joined(separator: ", ")),
            "Messages:     \(lines.count)",
            "Order:        \(oldestFirst ? "oldest" : "most recent") first",
            String(repeating: "=", count: 72),
            "",
        ]
        let content = (header + [lines.joined(separator: "\n\n")]).joined(separator: "\n") + "\n"
        try content.write(
            to: output.appendingPathComponent(filename + ".txt"), atomically: true, encoding: .utf8)
        filesWritten += 1
        totalMessages += lines.count
    }
    return (filesWritten, totalMessages)
}
