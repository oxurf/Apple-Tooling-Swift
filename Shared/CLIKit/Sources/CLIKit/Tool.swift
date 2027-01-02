import ArgumentParser
import Foundation

public enum Tool {
    /// Printed by `--version`. The tools are released together, so they share one number.
    public static let version = "1.0.0"
}

/// Progress, warnings and "nothing found" go to stderr, so that stdout holds only the result.
public enum Log {
    public static func info(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    public static func warning(_ message: String) { info("warning: " + message) }
}

/// An error with a message for the user. ArgumentParser prints it as `Error: …` and exits with 1.
public enum ToolError: Error, LocalizedError, CustomStringConvertible {
    case message(String)

    public var description: String {
        switch self {
        case .message(let text): return text
        }
    }

    public var errorDescription: String? { description }
}

/// Throw this when a valid selection matches nothing: the message goes to stderr, stdout stays
/// empty and the exit status is 0.
public func noResults(_ message: String) -> Error {
    Log.info(message)
    return ExitCode.success
}

/// The URL of a path typed by the user. The shell leaves the `~` of `--db=~/x` alone.
public func expandedURL(_ path: String, isDirectory: Bool = false) -> URL {
    let expanded = (path as NSString).expandingTildeInPath
    return isDirectory
        ? URL(fileURLWithPath: expanded, isDirectory: true) : URL(fileURLWithPath: expanded)
}

/// For comparing names: ignores case, accents, width and surrounding whitespace.
public func fold(_ value: String) -> String {
    value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Keeps command lines from before a tool had subcommands working.
public enum LegacyArguments {
    /// Puts `subcommand` first if the arguments start with an option of that subcommand.
    /// Help, version and completion requests belong to the tool itself.
    public static func inserting(_ subcommand: String, in arguments: [String]) -> [String] {
        guard let first = arguments.first, first.hasPrefix("-") else { return arguments }
        let own = ["-h", "--help", "-help", "--version"]
        if own.contains(first) || first.hasPrefix("--generate-completion-script")
            || first.hasPrefix("--experimental-")
        {
            return arguments
        }
        return [subcommand] + arguments
    }
}
