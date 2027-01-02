import ArgumentParser
import CLIKit
import Foundation

/// Options that decide *which* correspondence is selected. Shared by every subcommand.
struct SelectionOptions: ParsableArguments {
    @Option(
        name: .shortAndLong,
        help: ArgumentHelp(
            "Mail data directory: a version folder such as ~/Library/Mail/V10, or its parent. Defaults to the newest ~/Library/Mail/V*.",
            valueName: "dir")
    )
    var mailDirectory: String?

    @Option(
        name: .customLong("mailbox"),
        help: ArgumentHelp(
            "Only messages filed in this Mail mailbox. Repeat to include several mailboxes. Match a mailbox name, path or full Mail mailbox URL.",
            valueName: "name")
    )
    var mailboxes: [String] = []

    /// Threads keep only their emails inside the window.
    @OptionGroup var dates: DateOptions

    @Option(
        name: .customLong("party"),
        help: ArgumentHelp(
            "Only threads in which this address took part, as sender, To, Cc or Bcc of any email. Give it more than once to require all of those addresses.",
            valueName: "address")
    )
    var parties: [String] = []

    @Flag(
        help:
            "With --party: within each thread, keep only the emails that feature the party address in From, To, Cc or Bcc (with several --party options, an email must feature all of them). Counts, timestamps and participants then describe just those emails."
    )
    var only = false

    @Option(help: ArgumentHelp("Skip threads with fewer than this many emails.", valueName: "n"))
    var minMessages: Int = 1

    @Flag(help: "Include messages Mail has flagged as deleted.")
    var includeDeleted = false

    mutating func validate() throws {
        if only && parties.isEmpty {
            throw ValidationError("--only needs at least one --party.")
        }
        if minMessages < 1 {
            throw ValidationError("--min-messages must be at least 1.")
        }
    }
}

/// Everything the subcommands need once the database has been read.
struct LoadedMail {
    let location: MailLocation
    /// Chronological, de-duplicated.
    let messages: [Message]
    let threads: [MailThread]
    /// The --party addresses, lowercased, de-duplicated and sorted.
    let parties: [String]
    /// Mailbox paths selected by --mailbox, in resolved URL order.
    let mailboxes: [String]
    let rangeDescription: String?
}

extension SelectionOptions {
    /// Resolves the Mail folder, reads a private copy of the Envelope Index and builds the threads.
    func load() throws -> LoadedMail {
        let location = try MailLocation.resolve(override: mailDirectory)
        Log.info("Mail data: \(location.root.path)")

        // Inclusive Unix-second bounds.
        let window = dates.window
        let lower = window.lower.map { Int64($0.timeIntervalSince1970.rounded(.down)) } ?? .min
        let upper = window.upper.map {
            Int64($0.timeIntervalSince1970.rounded(.down)) - (window.upperExclusive ? 1 : 0)
        } ?? .max

        let snapshot: DatabaseSnapshot
        do {
            snapshot = try DatabaseSnapshot.make(from: location.databaseURL)
        } catch {
            throw ToolError.message(
                """
                Could not copy \(location.databaseURL.path): \(error.localizedDescription)
                If this is a permissions error, grant Full Disk Access to your terminal \
                (System Settings > Privacy & Security > Full Disk Access) and try again.
                """)
        }
        defer { snapshot.remove() }

        let database = try SQLiteConnection(path: snapshot.databaseURL.path, readOnly: false)
        let availableMailboxes = try MailStore.loadMailboxURLs(from: database)
        let selectedMailboxURLs = try MailboxSelection.resolve(mailboxes, available: availableMailboxes)
        let query = MailQuery(from: lower, to: upper, includeDeleted: includeDeleted)
        var messages = try MailStore.loadMessages(from: database, query: query)
        Log.info("Loaded \(messages.count) messages in range")

        if !selectedMailboxURLs.isEmpty {
            let selected = Set(selectedMailboxURLs)
            messages = messages.compactMap { message in
                var copy = message
                copy.copies = message.copies.filter { selected.contains($0.mailboxURL) }
                return copy.copies.isEmpty ? nil : copy
            }
            Log.info("Kept \(messages.count) messages in selected mailbox(es)")
        }

        let partySet = Set(
            parties
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { !$0.isEmpty }
        )

        if only {
            // Narrow to the emails that feature every --party address in From, To, Cc or Bcc.
            messages = messages.filter { partySet.isSubset(of: $0.involvedAddresses) }
            Log.info(
                "Kept \(messages.count) emails featuring \(partySet.sorted().joined(separator: ", "))"
            )
        }

        let threads = MailThread.build(from: messages, parties: partySet, minMessages: minMessages)

        return LoadedMail(
            location: location,
            messages: messages,
            threads: threads,
            parties: partySet.sorted(),
            mailboxes: selectedMailboxURLs.map(MailboxSelection.displayName(for:)),
            rangeDescription: dates.rangeDescription
        )
    }
}
