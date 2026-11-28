import Foundation

/// A file or folder in the sidebar tree (F25).
public struct FileNode: Equatable, Sendable {
    public let name: String
    /// Path relative to the window's folder.
    public let path: String
    /// Folders have children (possibly empty); files have nil.
    public let children: [FileNode]?

    public var isFolder: Bool { children != nil }

    public init(name: String, path: String, children: [FileNode]?) {
        self.name = name
        self.path = path
        self.children = children
    }
}

public enum FileTree {
    /// Builds a tree from relative file paths: folders first, then files, each sorted
    /// the way Finder sorts names ("note2" before "note10").
    public static func build(from paths: [String]) -> [FileNode] {
        final class Folder {
            var folders: [String: Folder] = [:]
            var files: [String] = []
        }
        let root = Folder()
        for path in paths {
            var parts = path.split(separator: "/").map(String.init)
            guard let file = parts.popLast() else { continue }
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
            folder.files.append(file)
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

    private static func finderOrder(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }
}
