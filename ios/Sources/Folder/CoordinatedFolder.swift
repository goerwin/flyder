import FlyderCore
import Foundation

/// A folder on disk or in iCloud Drive. Reads go through `NSFileCoordinator`, so another app
/// or iCloud never hands over a half-written file, and a file only in iCloud is downloaded
/// first. All of it runs off the main thread.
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
}
