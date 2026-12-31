import Foundation

struct PdfFile: Equatable {
    /// Path relative to the scanned folder, e.g. `contracts/2025/acme.pdf`.
    let relativePath: String
    let url: URL
}

enum PdfFolder {
    /// Every PDF under `path`, at any depth, sorted by relative path.
    /// Hidden files and folders are skipped, and symlinked folders inside it are not followed.
    static func files(in path: String) throws -> [PdfFile] {
        let root = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            .resolvingSymlinksInPath()
        let fileManager = FileManager.default

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory) else {
            throw PdfError.message("folder not found: \(root.path)")
        }
        guard isDirectory.boolValue else {
            throw PdfError.message("not a folder: \(root.path)")
        }
        // The enumerator silently skips what it cannot read, so check the folder itself first.
        do {
            _ = try fileManager.contentsOfDirectory(atPath: root.path)
        } catch {
            throw PdfError.message("cannot read \(root.path): \(error.localizedDescription)")
        }
        guard let enumerator = fileManager.enumerator(atPath: root.path) else {
            throw PdfError.message("cannot list \(root.path)")
        }

        var files: [PdfFile] = []
        while let relativePath = enumerator.nextObject() as? String {
            let name = (relativePath as NSString).lastPathComponent
            let isFolder =
                (enumerator.fileAttributes?[.type] as? FileAttributeType) == .typeDirectory
            if name.hasPrefix(".") {
                if isFolder { enumerator.skipDescendants() }
                continue
            }
            if isFolder || (name as NSString).pathExtension.lowercased() != "pdf" { continue }
            files.append(
                PdfFile(relativePath: relativePath, url: root.appendingPathComponent(relativePath)))
        }
        return files.sorted { $0.relativePath < $1.relativePath }
    }
}
