import ArgumentParser
import CLIKit
import Foundation
import VoiceMemosKit

/// Options that decide which recordings are selected. Shared by the subcommands.
struct SelectionOptions: ParsableArguments {
    @Option(
        name: .customLong("db"),
        help: ArgumentHelp("Path to CloudRecordings.db.", valueName: "path"))
    var databasePath = NSString(
        string: VoiceMemosLibrary.defaultDatabaseURL.path).abbreviatingWithTildeInPath

    @OptionGroup var dates: DateOptions

    @Option(
        name: [.customLong("search"), .customShort("s")],
        help: ArgumentHelp(
            "Boolean expression matched against the title, e.g. '(foo and bar) or (alice and bob)'.",
            valueName: "expression"))
    var search: String?

    mutating func validate() throws {
        guard let search else { return }
        do {
            _ = try SearchExpression.parse(search)
        } catch {
            throw ValidationError("Invalid --search expression: \(error.localizedDescription)")
        }
    }

    /// The matching recordings, oldest first.
    func load() throws -> [Recording] {
        let window = dates.window
        // The library's interval leaves its end out.
        let end = window.upperExclusive ? window.upper : window.upper.map {
            Date(timeIntervalSinceReferenceDate: $0.timeIntervalSinceReferenceDate.nextUp)
        }
        return try VoiceMemosLibrary(databaseURL: expandedURL(databasePath)).search(
            SearchCriteria(
                date: .interval(start: window.lower, end: end),
                titleExpression: try search.map { try SearchExpression.parse($0) }))
    }
}

let searchHelp = """
    --search matches the recording title against a boolean expression. Terms are case- and \
    accent-insensitive substrings; combine them with and / or and group them with parentheses. \
    "and" binds tighter than "or", so use parentheses when mixing them. Put phrases that contain \
    spaces in double quotes ("team meeting"); a quoted "and" or "or" is an ordinary term. Adjacent \
    terms need an explicit operator. Wrap the whole expression in single quotes so your shell \
    leaves it alone.
    """
