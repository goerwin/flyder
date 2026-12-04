import FlyderCore
import Foundation

/// Where the open folder's bookmark is kept between launches (port).
protocol FolderMemory {
    func savedBookmark() -> Data?
    func saveBookmark(_ bookmark: Data?)
}

/// Turns a picked folder into data that outlives the app, and back (port).
protocol FolderBookmarks {
    func bookmark(for folder: URL) throws -> Data
    /// A stale bookmark still resolves, but should be made again and saved.
    func resolve(_ bookmark: Data) throws -> (folder: URL, isStale: Bool)
    /// Folders from outside the app (Files, iCloud Drive) need access started before use.
    func startAccess(to folder: URL)
    func stopAccess(to folder: URL)
}

/// The files of the open folder (port). Paths are relative to the folder.
protocol FolderAccess: Sendable {
    func list() async throws -> FolderListing
    /// The file is only in iCloud: reading it waits for the download.
    func needsDownload(_ path: String) -> Bool
    func read(_ path: String) async throws -> TextFile
    func write(_ file: TextFile, to path: String) async throws
}
