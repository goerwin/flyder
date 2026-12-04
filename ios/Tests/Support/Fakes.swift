import FlyderCore
import Foundation
@testable import FlyderMobile

final class InMemoryFolderMemory: FolderMemory {
    var bookmark: Data?

    init(bookmark: Data? = nil) { self.bookmark = bookmark }

    func savedBookmark() -> Data? { bookmark }
    func saveBookmark(_ bookmark: Data?) { self.bookmark = bookmark }
}

/// A bookmark is the folder's path; one starting with "stale:" resolves but is stale.
final class FakeBookmarks: FolderBookmarks {
    /// Folders whose bookmarks no longer resolve.
    var gone: Set<String> = []
    private(set) var accessed: Set<URL> = []

    static func bookmark(_ path: String, stale: Bool = false) -> Data { Data(((stale ? "stale:" : "") + path).utf8) }

    func bookmark(for folder: URL) throws -> Data { Self.bookmark(folder.path) }

    func resolve(_ bookmark: Data) throws -> (folder: URL, isStale: Bool) {
        let text = String(decoding: bookmark, as: UTF8.self)
        let path = text.replacingOccurrences(of: "stale:", with: "")
        guard !gone.contains(path) else { throw CocoaError(.fileNoSuchFile) }
        return (URL(fileURLWithPath: path), text.hasPrefix("stale:"))
    }

    func startAccess(to folder: URL) { accessed.insert(folder) }
    func stopAccess(to folder: URL) { accessed.remove(folder) }
}

/// A folder of text files in memory. A missing one fails to list.
struct InMemoryFolder: FolderAccess {
    var files: [String: Data] = [:]
    var isMissing = false
    /// Files only in iCloud: reading one waits until `downloads` lets it through.
    var inCloud: Set<String> = []
    var downloads = Gate()

    init(_ texts: [String: String] = [:]) {
        files = texts.mapValues { Data($0.utf8) }
    }

    func list() async throws -> FolderListing {
        guard !isMissing else { throw CocoaError(.fileReadNoSuchFile) }
        return FolderListing(files: Array(files.keys), folders: Array(Set(files.keys.flatMap(FileTree.ancestors(of:)))))
    }

    func needsDownload(_ path: String) -> Bool { inCloud.contains(path) }

    func read(_ path: String) async throws -> TextFile {
        if inCloud.contains(path) { await downloads.wait() }
        guard let data = files[path] else { throw CocoaError(.fileReadNoSuchFile) }
        return try TextFile(decoding: data)
    }
}

/// Holds whoever waits on it until `open()`.
final class Gate: Sendable {
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() { (stream, continuation) = AsyncStream.makeStream() }

    func wait() async { for await _ in stream { return } }
    func open() { continuation.finish() }
}
