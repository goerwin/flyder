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
final class InMemoryFolder: FolderAccess, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data]
    var isMissing = false
    /// Files only in iCloud: reading one waits until `downloads` lets it through.
    var inCloud: Set<String> = []
    let downloads = Gate()

    init(_ texts: [String: String] = [:]) {
        storage = texts.mapValues { Data($0.utf8) }
    }

    var files: [String: Data] {
        get { lock.withLock { storage } }
        set { lock.withLock { storage = newValue } }
    }

    func text(_ path: String) -> String? { files[path].map { String(decoding: $0, as: UTF8.self) } }

    func list() async throws -> FolderListing {
        guard !isMissing else { throw CocoaError(.fileReadNoSuchFile) }
        let paths = Array(files.keys)
        return FolderListing(files: paths, folders: Array(Set(paths.flatMap(FileTree.ancestors(of:)))))
    }

    func needsDownload(_ path: String) -> Bool { inCloud.contains(path) }

    func read(_ path: String) async throws -> TextFile {
        if inCloud.contains(path) { await downloads.wait() }
        guard let data = files[path] else { throw CocoaError(.fileReadNoSuchFile) }
        return try TextFile(decoding: data)
    }

    func write(_ file: TextFile, to path: String) async throws {
        files[path] = file.encoded()
    }
}

/// Stands in for the auto-save pause: each pause waits until `endAll()`.
@MainActor
final class Pauses {
    private var gates: [Gate] = []
    var waiting: Int { gates.count }

    func pause() async {
        let gate = Gate()
        gates.append(gate)
        await gate.wait()
    }

    func endAll() {
        gates.forEach { $0.open() }
        gates = []
    }
}

/// Lets queued main-actor tasks run.
@MainActor
func settle() async {
    for _ in 0..<50 { await Task.yield() }
}

/// Holds whoever waits on it until `open()`.
final class Gate: Sendable {
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() { (stream, continuation) = AsyncStream.makeStream() }

    func wait() async { for await _ in stream { return } }
    func open() { continuation.finish() }
}
