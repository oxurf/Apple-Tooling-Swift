import ArgumentParser

/// The order of the items in an exported file.
public struct OrderOptions: ParsableArguments {
    @Flag(help: "Newest first (default: oldest first).")
    public var newestFirst = false

    /// Chat exports used to be newest first, and had this flag for what is now the default.
    @Flag(help: .hidden)
    var oldestFirst = false

    public init() {}

    public func validate() throws {
        if newestFirst && oldestFirst {
            throw ValidationError("--newest-first cannot be combined with --oldest-first.")
        }
    }
}
