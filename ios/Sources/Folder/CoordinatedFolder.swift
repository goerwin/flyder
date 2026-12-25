import FlyderCore
import Foundation

/// A folder on disk or in iCloud Drive. Reads and writes go through `NSFileCoordinator`, so
/// neither side sees a half-written file from another app or iCloud, and a file only in
/// iCloud is downloaded first. All of it runs off the main thread.
struct CoordinatedFolder: FolderAccess {
    let url: URL
    private let watches = FileWatches()

    init(url: URL) {
        self.url = url
    }

    func list() async throws -> FolderListing {
        try await FileManagerFileLister().list(url.path, includeIgnored: true)
    }

    func needsDownload(_ path: String) -> Bool {
        LocalFileSystem().needsDownload(url.appending(path: path).path)
    }

    func read(_ path: String) async throws -> TextFile {
        let file = url.appending(path: path)
        let watches = watches
        return try await Task.detached(priority: .userInitiated) {
            var coordinationError: NSError?
            var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
            watches.coordinator(for: file).coordinate(readingItemAt: file, options: [], error: &coordinationError) { url in
                result = Result { try Data(contentsOf: url) }
            }
            if let coordinationError { throw coordinationError }
            return try TextFile(decoding: result.get())
        }.value
    }

    func write(_ file: TextFile, to path: String) async throws {
        let url = url.appending(path: path)
        let data = file.encoded()
        let watches = watches
        try await Task.detached(priority: .userInitiated) {
            var coordinationError: NSError?
            var result: Result<Void, Error> = .success(())
            watches.coordinator(for: url).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { url in
                result = Result {
                    guard FileManager.default.fileExists(atPath: url.path) else {
                        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                        return try data.write(to: url, options: .atomic)
                    }
                    do {
                        try data.write(to: url, options: .atomic)
                    } catch CocoaError.fileWriteNoPermission {
                        // A file picked by itself: iOS may not let the app put another one in its place.
                        try data.write(to: url)
                    }
                }
            }
            if let coordinationError { throw coordinationError }
            try result.get()
        }.value
    }

    func create(_ path: String) async throws {
        let url = url.appending(path: path)
        try await coordinate {
            var error: NSError?
            var result: Result<Void, Error> = .success(())
            NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &error) { url in
                result = Result { try Data().write(to: url, options: .withoutOverwriting) }
            }
            if let error { throw error }
            try result.get()
        }
    }

    func delete(_ path: String) async throws {
        let url = url.appending(path: path)
        let watches = watches
        try await coordinate {
            var error: NSError?
            var result: Result<Void, Error> = .success(())
            watches.coordinator(for: url).coordinate(writingItemAt: url, options: .forDeleting, error: &error) { url in
                result = Result { try FileManager.default.removeItem(at: url) }
            }
            if let error { throw error }
            try result.get()
        }
    }

    func move(_ path: String, to newPath: String) async throws {
        let (source, destination) = (url.appending(path: path), url.appending(path: newPath))
        let watches = watches
        try await coordinate {
            var error: NSError?
            var result: Result<Void, Error> = .success(())
            let coordinator = watches.coordinator(for: source)
            coordinator.coordinate(writingItemAt: source, options: .forMoving, writingItemAt: destination, options: .forReplacing, error: &error) { from, to in
                result = Result {
                    // Only the case changes ("a.md" to "A.md"): it's the same file, so no "already exists".
                    let sameFile = from.path.lowercased() == to.path.lowercased()
                    guard sameFile || !FileManager.default.fileExists(atPath: to.path) else { throw CocoaError(.fileWriteFileExists) }
                    try FileManager.default.moveItem(at: from, to: to)
                    coordinator.item(at: from, didMoveTo: to)
                }
            }
            if let error { throw error }
            try result.get()
        }
    }

    func url(of path: String) -> URL { url.appending(path: path) }

    func watch(_ path: String, onEvent: @escaping @Sendable (FileEvent) -> Void) -> FileWatching {
        let file = url.appending(path: path)
        let watch = FileWatch(file, in: url, onEvent: onEvent)
        watches.add(watch, for: file)
        return watch
    }

    /// File coordination blocks its thread, so it never runs on the main one.
    private func coordinate(_ work: @escaping @Sendable () throws -> Void) async throws {
        try await Task.detached(priority: .userInitiated, operation: work).value
    }
}
