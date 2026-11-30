import Foundation

/// A file or folder in the sidebar tree (F25).
public struct FileNode: Equatable, Sendable {
    public let name: String
    /// Path relative to the window's folder.
    public let path: String
    /// Folders have children (possibly empty); files have nil.
    /// An ignored folder's children aren't known until it's read from disk.
    public let children: [FileNode]?
    /// Gitignored: shown muted, and skipped by Cmd+P and folder search (F29).
    public let isIgnored: Bool

    public var isFolder: Bool { children != nil }

    public init(name: String, path: String, children: [FileNode]?, isIgnored: Bool = false) {
        self.name = name
        self.path = path
        self.children = children
        self.isIgnored = isIgnored
    }
}

/// A file or folder found in a folder on disk.
public struct DirectoryEntry: Equatable, Sendable {
    public let name: String
    public let isFolder: Bool

    public init(name: String, isFolder: Bool) {
        self.name = name
        self.isFolder = isFolder
    }
}

public enum FileTree {
    /// Never shown or searched, like VS Code's defaults.
    public static let alwaysHidden = [".git", ".DS_Store"]

    /// A folder's children: the listed (not ignored) ones, plus what else is on disk,
    /// marked ignored. Folders first, Finder order.
    public static func children(listed: [FileNode], onDisk: [DirectoryEntry], folder: String) -> [FileNode] {
        let names = Set(listed.map(\.name))
        let prefix = folder.isEmpty ? "" : folder + "/"
        let ignored = onDisk
            .filter { !names.contains($0.name) && !alwaysHidden.contains($0.name) }
            .map { FileNode(name: $0.name, path: prefix + $0.name, children: $0.isFolder ? [] : nil, isIgnored: true) }
        guard !ignored.isEmpty else { return listed }
        return (listed + ignored).sorted { a, b in
            a.isFolder != b.isFolder ? a.isFolder : finderOrder(a.name, b.name)
        }
    }

    /// Builds a tree from relative file and folder paths: folders first, then files, each
    /// sorted the way Finder sorts names ("note2" before "note10"). Files' folders are added
    /// even when `folders` misses them; `folders` adds the empty ones.
    public static func build(files paths: [String], folders: [String] = []) -> [FileNode] {
        final class Folder {
            var folders: [String: Folder] = [:]
            var files: [String] = []
        }
        let root = Folder()
        func folder(at parts: some Sequence<String>) -> Folder {
            var folder = root
            for part in parts {
                if let next = folder.folders[part] {
                    folder = next
                } else {
                    let next = Folder()
                    folder.folders[part] = next
                    folder = next
                }
            }
            return folder
        }
        for path in folders {
            _ = folder(at: path.split(separator: "/").map(String.init))
        }
        for path in paths {
            var parts = path.split(separator: "/").map(String.init)
            guard let file = parts.popLast() else { continue }
            folder(at: parts).files.append(file)
        }
        func nodes(of folder: Folder, prefix: String) -> [FileNode] {
            let folders = folder.folders.keys.sorted(by: finderOrder).map { name in
                FileNode(name: name, path: prefix + name, children: nodes(of: folder.folders[name]!, prefix: prefix + name + "/"))
            }
            let files = folder.files.sorted(by: finderOrder).map { FileNode(name: $0, path: prefix + $0, children: nil) }
            return folders + files
        }
        return nodes(of: root, prefix: "")
    }

    /// The folders containing `path`, outermost first ("a/b/c.md" -> ["a", "a/b"]).
    public static func ancestors(of path: String) -> [String] {
        let parts = path.split(separator: "/").dropLast()
        return parts.indices.map { parts[...$0].joined(separator: "/") }
    }

    /// Where `path` goes when dragged into `folder` ("" is the root), all relative.
    /// nil when the move makes no sense: into itself or a folder inside it, or where it already is.
    public static func moveDestination(of path: String, into folder: String) -> String? {
        if folder == path || folder.hasPrefix(path + "/") { return nil }
        let parent = (path as NSString).deletingLastPathComponent
        if parent == folder { return nil }
        let name = (path as NSString).lastPathComponent
        return folder.isEmpty ? name : folder + "/" + name
    }

    private static func finderOrder(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }
}
