import CLIKit
import Foundation

struct PdfFile: Equatable {
    /// Short name used in reports, unique within a run, e.g. `contracts/2025/acme.pdf`.
    let name: String
    let url: URL
}

/// Turns the `--path` values into the list of PDFs to read.
enum PdfFinder {
    /// Every PDF named by `paths`, each of which is a PDF file or a folder searched at any depth.
    /// A file reached through more than one path is listed once. Throws if any path is unusable.
    ///
    /// A PDF found in a folder is named by its path inside that folder, preceded by the folder's
    /// name when there are several paths. A PDF given directly is named by its file name. Names
    /// that would clash get more of their parent folders.
    static func files(in paths: [String]) throws -> [PdfFile] {
        var seen = Set<String>()
        var found: [(url: URL, depth: Int)] = []

        for path in paths {
            let root = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                .resolvingSymlinksInPath().standardizedFileURL
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory) else {
                throw ToolError.message("not found: \(root.path)")
            }

            var inRoot: [(url: URL, depth: Int)] = []
            if isDirectory.boolValue {
                for relativePath in try search(root) {
                    let depth = (relativePath as NSString).pathComponents.count
                    inRoot.append(
                        (root.appendingPathComponent(relativePath), depth + (paths.count > 1 ? 1 : 0)))
                }
                if inRoot.isEmpty { Log.warning("no PDF files under \(root.path)") }
            } else {
                guard root.pathExtension.lowercased() == "pdf" else {
                    throw ToolError.message("not a PDF file or a folder: \(root.path)")
                }
                guard FileManager.default.isReadableFile(atPath: root.path) else {
                    throw ToolError.message("cannot read \(root.path)")
                }
                inRoot.append((root, 1))
            }

            for file in inRoot where seen.insert(identity(of: file.url)).inserted {
                found.append(file)
            }
        }
        return named(found).sorted { $0.name < $1.name }
    }

    /// Relative paths of the PDFs under `root`. Hidden files and folders are skipped,
    /// and symlinked folders inside it are not followed.
    private static func search(_ root: URL) throws -> [String] {
        let fileManager = FileManager.default
        // The enumerator silently skips what it cannot read, so check the folder itself first.
        do {
            _ = try fileManager.contentsOfDirectory(atPath: root.path)
        } catch {
            throw ToolError.message("cannot read \(root.path): \(error.localizedDescription)")
        }
        guard let enumerator = fileManager.enumerator(atPath: root.path) else {
            throw ToolError.message("cannot list \(root.path)")
        }

        var relativePaths: [String] = []
        while let relativePath = enumerator.nextObject() as? String {
            let name = (relativePath as NSString).lastPathComponent
            let isFolder =
                (enumerator.fileAttributes?[.type] as? FileAttributeType) == .typeDirectory
            if name.hasPrefix(".") {
                if isFolder { enumerator.skipDescendants() }
                continue
            }
            if isFolder || (name as NSString).pathExtension.lowercased() != "pdf" { continue }
            relativePaths.append(relativePath)
        }
        return relativePaths.sorted()
    }

    /// The same for every spelling of one file: symlinks, and different letter case on a
    /// case-insensitive volume.
    private static func identity(of url: URL) -> String {
        let path = url.resolvingSymlinksInPath().path
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
            let device = attributes[.systemNumber] as? Int,
            let inode = attributes[.systemFileNumber] as? Int
        else { return path }
        return "\(device):\(inode)"
    }

    /// Names each file by the last `depth` components of its path, adding components to
    /// any that clash.
    private static func named(_ found: [(url: URL, depth: Int)]) -> [PdfFile] {
        var depths = found.map(\.depth)
        func name(_ index: Int) -> String {
            let parts = found[index].url.pathComponents
            return depths[index] < parts.count
                ? parts.suffix(depths[index]).joined(separator: "/")
                : found[index].url.path
        }

        while true {
            let clashing = Dictionary(grouping: found.indices, by: name).values
                .filter { $0.count > 1 }
                .joined()
                .filter { depths[$0] < found[$0].url.pathComponents.count }
            if clashing.isEmpty { break }
            for index in clashing { depths[index] += 1 }
        }
        return found.indices.map { PdfFile(name: name($0), url: found[$0].url) }
    }
}
