import ArgumentParser
import Foundation

/// Options shared by `stats`, `topics` and `analyse`: who the user is.
struct ReportOptions: ParsableArguments {
    @Option(
        name: .customLong("my-address"),
        help: ArgumentHelp(
            "One of your own addresses; its emails are labelled with --me. Repeatable.",
            valueName: "address"))
    var myAddresses: [String] = []

    @Option(
        help: ArgumentHelp("Label for your own emails (default: Me). Needs --my-address.", valueName: "label"))
    var me: String?

    mutating func validate() throws {
        if me != nil && myAddresses.isEmpty {
            throw ValidationError("--me needs at least one --my-address.")
        }
    }

    /// Maps a message to the sender name shown in reports.
    func senderLabeller(names: [String: String]) -> (Message) -> String {
        let mine = Set(myAddresses.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        let people = PersonFormatter(names: names)
        let meLabel = me ?? "Me"
        return { mine.contains($0.senderEmail) ? meLabel : people.display($0.senderEmail) }
    }
}

extension LoadedMail {
    /// The emails of the selected threads, chronological. (`messages` also holds the emails of
    /// threads dropped by --party or --min-messages.)
    var selectedMessages: [Message] {
        threads.flatMap(\.messageIndexes).sorted().map { messages[$0] }
    }

    /// Header lines describing the selection.
    var selectionDescription: [String] {
        var lines: [String] = []
        if !mailboxes.isEmpty { lines.append("Mailbox:   \(mailboxes.joined(separator: ", "))") }
        if !parties.isEmpty { lines.append("Party:     \(parties.joined(separator: ", "))") }
        if let rangeDescription { lines.append("Selection: \(rangeDescription)") }
        return lines
    }
}
