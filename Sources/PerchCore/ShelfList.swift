import Foundation

/// The files on the shelf. It only remembers where files are: it never copies, moves, or
/// deletes them.
public struct ShelfList: Equatable, Sendable {
    public private(set) var files: [URL]

    public init(files: [URL] = []) {
        self.files = []
        add(files)
    }

    /// Adds files in order, skipping ones already on the shelf.
    public mutating func add(_ urls: [URL]) {
        for url in urls where url.isFileURL {
            let file = url.standardizedFileURL
            if !files.contains(where: { $0.path == file.path }) {
                files.append(file)
            }
        }
    }

    public mutating func remove(_ url: URL) {
        let path = url.standardizedFileURL.path
        files.removeAll { $0.path == path }
    }

    public mutating func removeAll() {
        files = []
    }

    /// Drops entries whose file has since been moved or deleted. Files on a drive that is not
    /// connected stay, because they come back with it.
    public mutating func removeMissing(exists: (URL) -> Bool) {
        files.removeAll { file in
            let parts = file.pathComponents
            if parts.count > 3, parts[1] == "Volumes", !exists(URL(fileURLWithPath: "/Volumes/\(parts[2])")) { return false }
            return !exists(file)
        }
    }

    public var paths: [String] { files.map(\.path) }

    public init(paths: [String]) {
        self.init(files: paths.map { URL(fileURLWithPath: $0) })
    }
}
