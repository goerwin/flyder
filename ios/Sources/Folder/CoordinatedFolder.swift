import FlyderCore
import Foundation

/// A folder on disk or in iCloud Drive. Reads and writes go through `NSFileCoordinator`, so
/// neither side sees a half-written file from another app or iCloud, and a file only in
/// iCloud is downloaded first. All of it runs off the main thread.
struct CoordinatedFolder: FolderAccess {
    let url: URL

    func list() async throws -> FolderListing {
        try await FileManagerFileLister().list(url.path, includeIgnored: true)
    }

    func needsDownload(_ path: String) -> Bool {
        LocalFileSystem().needsDownload(url.appending(path: path).path)
    }

    func read(_ path: String) async throws -> TextFile {
        let file = url.appending(path: path)
        return try await Task.detached(priority: .userInitiated) {
            var coordinationError: NSError?
            var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
            NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &coordinationError) { url in
                result = Result { try Data(contentsOf: url) }
            }
            if let coordinationError { throw coordinationError }
            return try TextFile(decoding: result.get())
        }.value
    }

    func write(_ file: TextFile, to path: String) async throws {
        let url = url.appending(path: path)
        let data = file.encoded()
        try await Task.detached(priority: .userInitiated) {
            var coordinationError: NSError?
            var result: Result<Void, Error> = .success(())
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { url in
                result = Result { try data.write(to: url, options: .atomic) }
            }
            if let coordinationError { throw coordinationError }
            try result.get()
        }.value
    }
}
