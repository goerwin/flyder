import FlyderCore

/// Unsaved text of files by path, shared by every window (F2). It outlives tabs and windows:
/// a file opened again, in any window, comes back with its unsaved text. Saving the file or
/// closing its tab with "Don't Save" forgets it.
@MainActor
final class UnsavedFiles {
    var byPath: [String: UnsavedText] = [:]

    /// A file or folder was renamed or moved.
    func pathDidMove(from source: String, to destination: String) {
        for (path, unsaved) in byPath {
            guard let moved = PathMove.moved(path, from: source, to: destination), moved != path else { continue }
            byPath[path] = nil
            byPath[moved] = unsaved
        }
    }
}
