import FlyderCore
import Foundation
@testable import FlyderMobile

final class InMemoryStateMemory: StateMemory {
    var state: SavedState

    init(_ state: SavedState = SavedState()) { self.state = state }

    func load() -> SavedState { state }
    func save(_ state: SavedState) { self.state = state }
}

/// A bookmark is the folder's path; one starting with "stale:" resolves but is stale.
final class FakeBookmarks: Bookmarks {
    /// Folders and files whose bookmarks no longer resolve.
    var gone: Set<String> = []
    private(set) var accessed: Set<URL> = []

    static func bookmark(_ path: String, stale: Bool = false) -> Data { Data(((stale ? "stale:" : "") + path).utf8) }

    func bookmark(for url: URL) throws -> Data {
        guard !gone.contains(url.path) else { throw CocoaError(.fileNoSuchFile) }
        return Self.bookmark(url.path)
    }

    func resolve(_ bookmark: Data) throws -> (url: URL, isStale: Bool) {
        let text = String(decoding: bookmark, as: UTF8.self)
        let path = text.replacingOccurrences(of: "stale:", with: "")
        guard !gone.contains(path) else { throw CocoaError(.fileNoSuchFile) }
        return (URL(fileURLWithPath: path), text.hasPrefix("stale:"))
    }

    func startAccess(to url: URL) { accessed.insert(url) }
    func stopAccess(to url: URL) { accessed.remove(url) }
}

/// A folder of text files in memory. A missing one fails to list.
final class InMemoryFolder: FolderAccess, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data]
    var isMissing = false
    var failsWrites = false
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
        if failsWrites { throw CocoaError(.fileWriteOutOfSpace) }
        files[path] = file.encoded()
    }

    func create(_ path: String) async throws {
        guard files[path] == nil else { throw CocoaError(.fileWriteFileExists) }
        files[path] = Data()
    }

    func delete(_ path: String) async throws {
        guard files.removeValue(forKey: path) != nil else { throw CocoaError(.fileNoSuchFile) }
    }

    func move(_ path: String, to newPath: String) async throws {
        guard files[newPath] == nil else { throw CocoaError(.fileWriteFileExists) }
        guard let data = files.removeValue(forKey: path) else { throw CocoaError(.fileNoSuchFile) }
        files[newPath] = data
    }

    func url(of path: String) -> URL { URL(fileURLWithPath: "/folder").appending(path: path) }

    private var watchers: [String: @Sendable (FileEvent) -> Void] = [:]

    func watch(_ path: String, onEvent: @escaping @Sendable (FileEvent) -> Void) -> FileWatching {
        lock.withLock { watchers[path] = onEvent }
        return Watching { [weak self] in _ = self?.lock.withLock { self?.watchers.removeValue(forKey: path) } }
    }

    /// Another device changes the file (`text`), moves it, or deletes it.
    func changeElsewhere(_ path: String, text: String) {
        files[path] = Data(text.utf8)
        lock.withLock { watchers[path] }?(.changed)
    }

    func moveElsewhere(_ path: String, to newPath: String?) {
        let data = files.removeValue(forKey: path)
        if let newPath { files[newPath] = data }
        lock.withLock { watchers[path] }?(.moved(to: newPath))
    }

    private final class Watching: FileWatching {
        let onStop: () -> Void
        init(_ onStop: @escaping () -> Void) { self.onStop = onStop }
        func stop() { onStop() }
    }
}

final class InMemoryRecordings: RecordingStore {
    var recordings: [VoiceRecording] = []
    private(set) var deletedAudio: [UUID] = []
    var duration = 5.0

    func load() -> [VoiceRecording] { recordings }
    func save(_ recordings: [VoiceRecording]) { self.recordings = recordings }
    func audio(of id: UUID) -> URL { FileManager.default.temporaryDirectory.appending(path: "\(id).aac") }
    func duration(of id: UUID) -> TimeInterval { duration }
    func deleteAudio(of id: UUID) { deletedAudio.append(id) }
}

final class InMemorySettings: VoiceSettings {
    var speechEngine = SpeechEngine.apple
    var backgroundMinutes = 5
}

final class FakeIndicator: RecordingIndicator {
    private(set) var isShown = false
    private(set) var result: VoiceNoteActivity.Result?

    func start(at date: Date) { isShown = true }
    func hearing(_ levels: [Float]) {}
    func saving() {}
    func waiting(_ result: VoiceNoteActivity.Result) { self.result = result }
    func end(result: VoiceNoteActivity.Result?) { (isShown, self.result) = (false, result) }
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
