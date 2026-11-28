import FlyderCore

/// The files of one window's folder, shared by the sidebar and Cmd+P so the
/// folder is listed once.
@MainActor
final class FolderIndex {
    /// Changes when the folder is renamed or moved outside Flyder (F23).
    var folder: String
    private let lister: FileLister
    /// Paths relative to `folder`, sorted, from the last listing.
    private(set) var files: [String] = []

    init(folder: String, lister: FileLister) {
        self.folder = folder
        self.lister = lister
    }

    /// Lists the folder again. Keeps the previous list if listing fails.
    @discardableResult
    func refresh() async -> [String] {
        if let listed = try? await lister.files(in: folder, includeIgnored: false) {
            files = listed.sorted()
        }
        return files
    }

    /// The path relative to the folder, or nil if it's outside it.
    func relativePath(of path: String) -> String? {
        DisplayPath.relative(path, to: folder)
    }

    func absolutePath(of relative: String) -> String {
        (folder.hasSuffix("/") ? folder : folder + "/") + relative
    }
}
