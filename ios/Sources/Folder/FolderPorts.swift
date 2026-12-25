import FlyderCore
import Foundation

/// What the app gets back on launch: the folder, the file, and where you were in it.
struct SavedState: Codable, Equatable {
    var folderBookmark: Data?
    /// The open file, relative to the folder.
    var file: String?
    /// The caret in the open file (UTF-16 offset), and how far it was scrolled.
    var caret = 0
    var scroll = 0.0
    /// Folders open in the drawer's tree.
    var expanded: Set<String> = []
    var recent = RecentItems()
    /// The default note, where voice notes go. In the open folder or anywhere else.
    var voiceNoteBookmark: Data?
}

/// Where `SavedState` is kept between launches (port).
protocol StateMemory {
    func load() -> SavedState
    func save(_ state: SavedState)
}

/// Turns a picked folder or file into data that outlives the app, and back (port).
protocol Bookmarks {
    func bookmark(for url: URL) throws -> Data
    /// A stale bookmark still resolves, but should be made again and saved.
    func resolve(_ bookmark: Data) throws -> (url: URL, isStale: Bool)
    /// What comes from outside the app (Files, iCloud Drive) needs access started before use.
    func startAccess(to url: URL)
    func stopAccess(to url: URL)
}

/// Something another app or device did to a watched file.
enum FileEvent: Equatable, Sendable {
    case changed
    /// The new path, relative to the folder; nil when it left the folder.
    case moved(to: String?)
    case deleted
}

protocol FileWatching: AnyObject {
    func stop()
}

/// The files of the open folder (port). Paths are relative to the folder.
protocol FolderAccess: Sendable {
    func list() async throws -> FolderListing
    /// The file is only in iCloud: reading it waits for the download.
    func needsDownload(_ path: String) -> Bool
    func read(_ path: String) async throws -> TextFile
    /// Creates the file, and its folders, if missing.
    func write(_ file: TextFile, to path: String) async throws
    /// A new empty file. Fails if something is already there.
    func create(_ path: String) async throws
    func delete(_ path: String) async throws
    /// Fails if something is already at `newPath`.
    func move(_ path: String, to newPath: String) async throws
    /// Calls `onEvent` when another app or device changes, moves or deletes the file, until
    /// `stop()`. The app's own reads and writes don't count.
    func watch(_ path: String, onEvent: @escaping @Sendable (FileEvent) -> Void) -> FileWatching
    /// Where the file is, to hand it to other apps (Share).
    func url(of path: String) -> URL
}
