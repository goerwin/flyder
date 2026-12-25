import Foundation

/// Bookmarks of security-scoped folders and files, like the ones the system pickers return.
struct SecurityScopedBookmarks: Bookmarks {
    func bookmark(for url: URL) throws -> Data {
        try url.bookmarkData()
    }

    func resolve(_ bookmark: Data) throws -> (url: URL, isStale: Bool) {
        var isStale = false
        let url = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
        return (url, isStale)
    }

    func startAccess(to url: URL) {
        // False for what needs no scope (like the app's own files); it can be read anyway.
        _ = url.startAccessingSecurityScopedResource()
    }

    func stopAccess(to url: URL) {
        url.stopAccessingSecurityScopedResource()
    }
}
