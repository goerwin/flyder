import FlyderCore

/// The files and folders of one window's folder, shared by the sidebar and Cmd+P so the
/// folder is listed once.
@MainActor
final class FolderIndex {
    /// Changes when the folder is renamed or moved outside Flyder (F23).
    var folder: String
    private let lister: FileLister
    /// Paths relative to `folder`, sorted, from the last listing. Never gitignored ones:
    /// the sidebar shows those itself, muted (F29).
    private(set) var files: [String] = []
    /// Folders relative to `folder`, from the last listing, empty ones included. Never gitignored ones.
    private(set) var folders: [String] = []
    /// What Cmd+P searches: `files`, plus gitignored files when the config asks (F32).
    var includeIgnored = false
    private var allFiles: [String] = []
    var searchableFiles: [String] { includeIgnored ? allFiles : files }

    init(folder: String, lister: FileLister) {
        self.folder = folder
        self.lister = lister
    }

    /// Lists the folder again. Keeps the previous list if listing fails.
    @discardableResult
    func refresh() async -> FolderListing {
        if let listed = try? await lister.list(folder, includeIgnored: false) {
            files = listed.files.sorted()
            folders = listed.folders.sorted()
        }
        if includeIgnored, let listed = try? await lister.list(folder, includeIgnored: true) {
            allFiles = listed.files.sorted()
        }
        return FolderListing(files: files, folders: folders)
    }

    /// The path relative to the folder, or nil if it's outside it.
    func relativePath(of path: String) -> String? {
        DisplayPath.relative(path, to: folder)
    }

    func absolutePath(of relative: String) -> String {
        (folder.hasSuffix("/") ? folder : folder + "/") + relative
    }
}
