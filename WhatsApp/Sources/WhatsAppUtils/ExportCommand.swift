import ArgumentParser
import CLIKit
import ChatKit
import Foundation

extension MediaMode: ExpressibleByArgument {}

struct ExportCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "export", abstract: "Export chats to one text file per chat.")

    @OptionGroup var selection: ChatSelection<StoreOptions>

    @Option(
        name: .shortAndLong,
        help: ArgumentHelp("Output directory (created if needed).", valueName: "dir"))
    var output = "whatsapp-export"

    @OptionGroup var order: OrderOptions

    @Option(
        help: ArgumentHelp(
            "Copy media next to the transcripts: images, or all (also video, audio, documents, GIFs, stickers).",
            valueName: "kind"))
    var media: MediaMode?

    @Option(
        help: ArgumentHelp("Folder containing WhatsApp's Media directory. Needs --media.", valueName: "dir"))
    var mediaRoot: String?

    mutating func validate() throws {
        if mediaRoot != nil && (media ?? .off) == .off {
            throw ValidationError("--media-root needs --media.")
        }
    }

    func run() throws {
        let (store, chats) = try selection.load()
        let output = expandedURL(self.output)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let mode = media ?? .off

        // Media lives next to the ORIGINAL database, not the temporary snapshot.
        let roots: [URL]
        if let mediaRoot {
            roots = [expandedURL(mediaRoot)]
        } else {
            let container = store.source.deletingLastPathComponent()
            roots = [container.appendingPathComponent("Message"), container]
        }
        if mode != .off,
            !roots.contains(where: {
                FileManager.default.fileExists(atPath: $0.appendingPathComponent("Media").path)
            })
        {
            Log.warning("no 'Media' folder found under \(roots.map(\.path).joined(separator: " or ")); use --media-root DIR")
        }

        var totals = MediaExport(mode: mode, roots: roots)
        var usedNames = Set<String>()
        var exported = 0
        var totalMessages = 0
        for chat in chats {
            let count = try exportChat(
                database: store.database, chat: chat.row, pushNames: store.pushNames,
                output: output, utc: selection.dates.utc, me: selection.me,
                newestFirst: order.newestFirst, window: selection.dates.window,
                usedNames: &usedNames, media: &totals)
            totalMessages += count
            if count > 0 { exported += 1 }
        }
        guard exported > 0 else { throw noResults("No messages match.") }
        print("\nExported \(totalMessages) message(s) in \(exported) chat(s) to \(output.standardizedFileURL.path)")
        if mode != .off {
            print(
                "Media: \(totals.copied) copied, \(totals.reused) already present, \(totals.missing) not on disk"
                    + (totals.failed > 0 ? ", \(totals.failed) failed" : ""))
        }
    }
}

// MARK: - --media (copying media files)

/// ZMEDIALOCALPATH looks like `Media/<jid>/a/b/<uuid>.jpg` and is relative to the folder that
/// contains `Media/` (on macOS: `.../group.net.whatsapp.WhatsApp.shared/Message`).
func resolveMedia(_ path: String, roots: [URL]) -> URL? {
    let fileManager = FileManager.default
    if path.hasPrefix("/") {
        return fileManager.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
    }
    return roots.map { $0.appendingPathComponent(path) }.first {
        fileManager.fileExists(atPath: $0.path)
    }
}

/// Copies one message's media file into `folder` and returns the text the transcript should show
/// instead of the original path. Never throws: a missing or uncopyable file is counted and
/// described in the transcript, so one bad file doesn't abort the whole export.
func exportMedia(
    row: SQLiteRow,
    timestamp: Date?,
    utc: Bool,
    folder: URL,
    folderName: String,
    media: inout MediaExport
) -> String {
    let relative = row.text("ZMEDIALOCALPATH") ?? ""
    guard !relative.isEmpty else {
        media.missing += 1
        return "(file not downloaded)"
    }
    guard let source = resolveMedia(relative, roots: media.roots) else {
        media.missing += 1
        return "(file not on disk: \(relative))"
    }

    // Chronological, collision-free name: <date>_<time>_<message id>.<ext>
    let stamp =
        timestamp.map {
            formatDate($0, utc: utc)
                .replacingOccurrences(of: " ", with: "_")
                .replacingOccurrences(of: ":", with: "")
        } ?? "undated"
    let ext = source.pathExtension.lowercased()
    let name = "\(stamp)_\(row.int("Z_PK"))" + (ext.isEmpty ? "" : ".\(ext)")
    let destination = folder.appendingPathComponent(name)

    let fileManager = FileManager.default
    if fileManager.fileExists(atPath: destination.path) {
        media.reused += 1
    } else {
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try fileManager.copyItem(at: source, to: destination)
            if let timestamp {
                try? fileManager.setAttributes(
                    [.creationDate: timestamp, .modificationDate: timestamp],
                    ofItemAtPath: destination.path
                )
            }
            media.copied += 1
        } catch {
            media.failed += 1
            return "(file copy failed: \(relative))"
        }
    }
    return "(file: \(folderName)/\(name))"
}

func exportChat(
    database: SQLiteDatabase,
    chat: SQLiteRow,
    pushNames: [String: String],
    output: URL,
    utc: Bool,
    me: String,
    newestFirst: Bool,
    window: DateWindow,
    usedNames: inout Set<String>,
    media: inout MediaExport
) throws -> Int {
    let sessionType = chat.int("ZSESSIONTYPE")
    let jid = chat.text("ZCONTACTJID") ?? ""
    let title = chatTitle(chat, pushNames: pushNames)
    let allRows = try database.rows(
        """
        SELECT m.Z_PK, m.ZMESSAGEDATE, m.ZISFROMME, m.ZMESSAGETYPE, m.ZGROUPEVENTTYPE,
               m.ZTEXT, m.ZPUSHNAME, m.ZFROMJID, m.ZSTARRED,
               gm.ZMEMBERJID, gm.ZCONTACTNAME,
               mi.ZMEDIALOCALPATH, mi.ZTITLE, mi.ZVCARDNAME, mi.ZLATITUDE,
               mi.ZLONGITUDE, mi.ZFILESIZE, mi.ZMOVIEDURATION
        FROM ZWAMESSAGE m
        LEFT JOIN ZWAMEDIAITEM mi ON mi.Z_PK = m.ZMEDIAITEM
        LEFT JOIN ZWAGROUPMEMBER gm ON gm.Z_PK = m.ZGROUPMEMBER
        WHERE m.ZCHATSESSION = ?
        ORDER BY m.ZMESSAGEDATE, m.Z_PK
        """,
        bindings: [String(chat.int("Z_PK"))]
    )

    let rows = allRows.filter { window.contains(date($0.double("ZMESSAGEDATE"), utc: utc)) }
    if rows.isEmpty { return 0 }

    let base = safeFilename(title)
    let suffix = safeFilename(
        jid.split(separator: "@", maxSplits: 1).first.map(String.init) ?? String(chat.int("Z_PK")),
        limit: 40)
    let stem = "\(base) [\(suffix)]"
    var filename = "\(stem).txt"
    var n = 1
    while usedNames.contains(filename.lowercased()) {
        n += 1
        filename = "\(stem) (\(n)).txt"
    }
    usedNames.insert(filename.lowercased())

    // Media goes next to the transcript, in a folder named after it (the folder is only
    // created when the first file is actually copied).
    let mediaFolderName = "\(filename.dropLast(".txt".count))_media"
    let mediaFolder = output.appendingPathComponent(mediaFolderName, isDirectory: true)

    let firstDate = rows.first.flatMap { date($0.double("ZMESSAGEDATE"), utc: utc) }
    let lastDate = rows.last.flatMap { date($0.double("ZMESSAGEDATE"), utc: utc) }
    let zone = utc ? "UTC" : (TimeZone.current.abbreviation() ?? "local time")
    var text = """
        Chat:      \(title)
        JID:       \(jid)
        Type:      \(sessionTypes[sessionType] ?? "type \(sessionType)")\(chat.int("ZARCHIVED") != 0 ? " (archived)" : "")
        Messages:  \(rows.count)
        Range:     \(formatDate(firstDate, utc: utc)) -> \(formatDate(lastDate, utc: utc)) (\(zone))
        Order:     \(newestFirst ? "newest" : "oldest") first
        Exported:  \(formatDate(Date(), utc: false))
        \(String(repeating: "=", count: 72))

        """

    // The query is chronological.
    let ordered = newestFirst ? Array(rows.reversed()) : rows
    var lastDay: String?
    for row in ordered {
        let timestamp = date(row.double("ZMESSAGEDATE"), utc: utc)
        let day = timestamp.map { String(formatDate($0, utc: utc).prefix(10)) }
        if let day, day != lastDay {
            text += "\n--- \(day) ---\n"
            lastDay = day
        }
        let sender = senderName(row: row, chat: chat, pushNames: pushNames, me: me)

        var fileReference: String?
        if media.mode.wants(messageType: row.int("ZMESSAGETYPE")) {
            fileReference = exportMedia(
                row: row, timestamp: timestamp, utc: utc,
                folder: mediaFolder, folderName: mediaFolderName, media: &media
            )
        }
        let body = messageBody(row, fileReference: fileReference)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "\n    ")
        let star = row.int("ZSTARRED") != 0 ? " *" : ""
        if [6, 10].contains(row.int("ZMESSAGETYPE")) {
            text += "[\(formatDate(timestamp, utc: utc))] \(body)\(star)\n"
        } else {
            text += "[\(formatDate(timestamp, utc: utc))] \(sender): \(body)\(star)\n"
        }
    }
    try text.write(to: output.appendingPathComponent(filename), atomically: true, encoding: .utf8)
    print(String(format: "%7d msgs  %@", rows.count, filename))
    return rows.count
}
