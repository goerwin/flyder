import Foundation

/// Bookmarks of security-scoped folders, like the ones the system folder picker returns.
struct SecurityScopedBookmarks: FolderBookmarks {
    func bookmark(for folder: URL) throws -> Data {
        try folder.bookmarkData()
    }

    func resolve(_ bookmark: Data) throws -> (folder: URL, isStale: Bool) {
        var isStale = false
        let folder = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
        return (folder, isStale)
    }

    func startAccess(to folder: URL) {
        // False for folders that need no scope (like the app's own); they can be read anyway.
        _ = folder.startAccessingSecurityScopedResource()
    }

    func stopAccess(to folder: URL) {
        folder.stopAccessingSecurityScopedResource()
    }
}
