import Foundation

/// The folders "New File..." offers, like a quick pick: the active file's folder, the folder
/// used last time and the root first, then every other folder alphabetically. Paths are
/// relative to the window's folder; "" is the root.
public enum NewFileTargets {
    public enum Kind: Equatable, Sendable {
        case activeFileFolder, lastUsed, root, folder
    }

    public struct Target: Equatable, Sendable {
        public let folder: String
        public let kind: Kind

        public init(folder: String, kind: Kind) {
            self.folder = folder
            self.kind = kind
        }
    }

    /// - Parameters:
    ///   - files: the folder's files (relative); their folders are the choices.
    ///   - activeFile: the active tab's file (relative), if it's inside the folder.
    ///   - lastUsed: the folder picked last time, offered only while it still exists.
    public static func targets(files: [String], activeFile: String?, lastUsed: String?) -> [Target] {
        var folders = Set<String>()
        for file in files {
            var folder = (file as NSString).deletingLastPathComponent
            while !folder.isEmpty, folders.insert(folder).inserted {
                folder = (folder as NSString).deletingLastPathComponent
            }
        }
        var targets: [Target] = []
        func addFirst(_ folder: String?, _ kind: Kind) {
            guard let folder, folder.isEmpty || folders.contains(folder),
                  !targets.contains(where: { $0.folder == folder }) else { return }
            targets.append(Target(folder: folder, kind: kind))
        }
        addFirst(activeFile.map { ($0 as NSString).deletingLastPathComponent }, .activeFileFolder)
        addFirst(lastUsed, .lastUsed)
        addFirst("", .root)
        let others = folders.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return targets + others.map { Target(folder: $0, kind: .folder) }
    }
}
