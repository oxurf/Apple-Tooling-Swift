import CLIKit
import CSQLite
import CryptoKit
import Foundation

/// Appends to `safaritabsbackup.log` and `.err`.
final class Logger {
    private let outputURL: URL
    private let errorURL: URL

    init(directory: URL) {
        outputURL = directory.appendingPathComponent("safaritabsbackup.log")
        errorURL = directory.appendingPathComponent("safaritabsbackup.err")
    }

    private func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date())
    }

    private func append(_ line: String, to url: URL) {
        let data = Data((line + "\n").utf8)
        do {
            if !FileManager.default.fileExists(atPath: url.path) {
                try data.write(to: url)
            } else {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            }
        } catch {
            Log.warning("unable to write log \(url.path): \(error.localizedDescription)")
        }
    }

    /// Also prints the line.
    func log(_ message: String) {
        let line = "\(timestamp()) \(message)"
        append(line, to: outputURL)
        print(line)
    }

    func error(_ message: String) { append("\(timestamp()) ERROR: \(message)", to: errorURL) }

    func trimLogs() throws {
        for url in [outputURL, errorURL] {
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let contents = try String(contentsOf: url, encoding: .utf8)
            let lines = contents.split(separator: "\n", omittingEmptySubsequences: false)
            if lines.count > 1000 {
                let retained = lines.suffix(500).joined(separator: "\n")
                try (retained + "\n").write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }
}

/// One backup run.
struct Backup {
    let source: URL
    let backupDirectory: URL
    let snapshotDirectory: URL
    var force = false
    let log: (String) -> Void

    /// Holds the content hash of the last successful backup, then the directory it was written to.
    private var stateFile: URL { snapshotDirectory.appendingPathComponent("content.sha") }

    func run() throws {
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw ToolError.message("database not found: \(source.path) (missing Full Disk Access?)")
        }
        for directory in [snapshotDirectory, backupDirectory] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let snapshot = snapshotDirectory.appendingPathComponent("SafariTabs.db")
        let destination = backupDirectory.appendingPathComponent(snapshot.lastPathComponent)

        log("Backing up...")
        try createSnapshot(from: source, at: snapshot)
        log("... done")

        log("Hashing...")
        // From the directory, which exists by now: standardizing a path gives a different result
        // once the file is there.
        let state = [try contentHash(of: snapshot), backupDirectory.standardizedFileURL.path]
        log("... done")
        // The hash alone is not enough: the last backup may have gone elsewhere, or been deleted.
        let previous = try? String(contentsOf: stateFile, encoding: .utf8)
            .split(separator: "\n").map(String.init)
        if !force, previous == state, FileManager.default.fileExists(atPath: destination.path) {
            log("No changes since last backup")
            return
        }

        log("Syncing...")
        try runRsync(snapshot: snapshot, destination: backupDirectory, log: log)
        log("... done")
        try (state.joined(separator: "\n") + "\n").write(to: stateFile, atomically: true, encoding: .utf8)
        log("Backup updated")
    }
}

private func createSnapshot(from source: URL, at destination: URL) throws {
    var sourceHandle: OpaquePointer?
    let sourceResult = sqlite3_open_v2(source.path, &sourceHandle, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil)
    guard sourceResult == SQLITE_OK, let sourceHandle else {
        let message = sourceHandle.map { String(cString: sqlite3_errmsg($0)) } ?? "unable to open source database"
        if let sourceHandle { sqlite3_close(sourceHandle) }
        throw ToolError.message(message)
    }
    defer { sqlite3_close(sourceHandle) }

    var destinationHandle: OpaquePointer?
    let destinationResult = sqlite3_open_v2(destination.path, &destinationHandle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
    guard destinationResult == SQLITE_OK, let destinationHandle else {
        let message = destinationHandle.map { String(cString: sqlite3_errmsg($0)) } ?? "unable to create snapshot database"
        if let destinationHandle { sqlite3_close(destinationHandle) }
        throw ToolError.message(message)
    }
    defer { sqlite3_close(destinationHandle) }

    guard let backup = sqlite3_backup_init(destinationHandle, "main", sourceHandle, "main") else {
        throw ToolError.message(String(cString: sqlite3_errmsg(destinationHandle)))
    }
    var result = sqlite3_backup_step(backup, -1)
    while result == SQLITE_BUSY || result == SQLITE_LOCKED {
        Thread.sleep(forTimeInterval: 0.1)
        result = sqlite3_backup_step(backup, -1)
    }
    let finishResult = sqlite3_backup_finish(backup)
    guard result == SQLITE_DONE, finishResult == SQLITE_OK else {
        throw ToolError.message(String(cString: sqlite3_errmsg(destinationHandle)))
    }
}

private func contentHash(of file: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    _ = try handle.read(upToCount: 100)
    var hasher = SHA256()
    while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
        hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}

private func runRsync(snapshot: URL, destination: URL, log: (String) -> Void) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/rsync")
    process.arguments = ["--stats", "-c", "-i", "--no-whole-file", "--inplace", snapshot.path, destination.path + "/"]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do {
        try process.run()
    } catch {
        throw ToolError.message("could not launch rsync: \(error)")
    }
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let lines = String(decoding: output, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: true)
    for line in lines { log("rsync: \(line)") }
    guard process.terminationStatus == 0 else {
        throw ToolError.message("rsync failed (exit code \(process.terminationStatus))")
    }
}
