import ArgumentParser
import CLIKit
import Foundation

@main
struct SafariUtilsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "safari-utils",
        abstract: "Back up Safari's tab groups.",
        version: Tool.version,
        subcommands: [BackupCommand.self])

    /// The former executable, `safari-tabs-backup`, had no subcommands and ran without arguments.
    static func main() {
        let name = URL(fileURLWithPath: CommandLine.arguments[0]).lastPathComponent
        let arguments = Array(CommandLine.arguments.dropFirst())
        if name == "safari-tabs-backup" && arguments.isEmpty {
            main(["backup"])
        } else {
            main(LegacyArguments.inserting("backup", in: arguments))
        }
    }
}

struct BackupCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "backup",
        abstract: "Snapshot the tabs database and sync it to the backup directory if it changed.",
        discussion: """
            The sync is skipped if the content is the same as in the last successful backup to the \
            same directory, and that backup is still there.
            """)

    @Option(
        name: [.customLong("db"), .customLong("database")],
        help: ArgumentHelp("Path to SafariTabs.db.", valueName: "path"))
    var database = "~/Library/Containers/com.apple.Safari/Data/Library/Safari/SafariTabs.db"

    @Option(help: ArgumentHelp("Where the backup goes (created if needed).", valueName: "dir"))
    var backupDir = "~/Library/Mobile Documents/com~apple~CloudDocs/SafariTabGroupsBackups"

    @Option(help: ArgumentHelp("Local snapshot and content hash (created if needed).", valueName: "dir"))
    var snapshotDir = "~/Library/Caches/safaritabsbackup"

    @Option(
        help: ArgumentHelp("Where safaritabsbackup.log and .err go (created if needed).", valueName: "dir"))
    var logDir = "~/Library/Logs"

    @Flag(help: "Sync even if nothing changed since the last backup.")
    var force = false

    func run() throws {
        let logDirectory = expandedURL(logDir)
        try FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
        let logger = Logger(directory: logDirectory)
        do {
            try logger.trimLogs()
            try Backup(
                source: expandedURL(database), backupDirectory: expandedURL(backupDir),
                snapshotDirectory: expandedURL(snapshotDir), force: force, log: logger.log
            ).run()
        } catch {
            // ArgumentParser prints the error on stderr.
            logger.error(String(describing: error))
            throw error
        }
    }
}
