import Foundation

extension URL {
    /// The file's path relative to `folder`. Nil when it's not inside.
    func path(in folder: URL) -> String? {
        let root = folder.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        // Through its folder: symlinks aren't resolved the same way for a file that's gone.
        let path = deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().appending(path: lastPathComponent).path
        return path.hasPrefix(root) ? String(path.dropFirst(root.count)) : nil
    }
}
