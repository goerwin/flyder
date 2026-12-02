import Foundation
import Synchronization
import FlyderCore

/// The real disk, with some files kept only in iCloud: reading one waits, like a download,
/// until the test calls `finishDownloads` (failing after 1 s, so a read that blocks the main
/// thread fails the test instead of hanging it).
final class CloudFileSystem: FileSystem {
    private let disk = LocalFileSystem()
    private let state = Mutex(State())
    private let downloaded = DispatchSemaphore(value: 0)

    private struct State {
        var inCloud: Set<String> = []
        var waiting = 0
        var reads = 0
    }

    /// Absolute paths kept only in iCloud.
    init(inCloud: Set<String>) {
        state.withLock { $0.inCloud = inCloud }
    }

    /// Reads (of any file) so far.
    var reads: Int { state.withLock(\.reads) }
    /// Downloads waiting for `finishDownloads`.
    var waiting: Int { state.withLock(\.waiting) }

    /// Lets every waiting read finish. The files are on the Mac from now on.
    func finishDownloads() {
        let count = state.withLock { state in
            state.inCloud = []
            return state.waiting
        }
        for _ in 0..<count { downloaded.signal() }
    }

    func read(_ path: String) throws -> Data {
        let waits = state.withLock { state in
            state.reads += 1
            guard state.inCloud.contains(path) else { return false }
            state.waiting += 1
            return true
        }
        if waits {
            // Read on the main thread, it would wait forever there: fail instead.
            let finished = downloaded.wait(timeout: .now() + 1) == .success
            state.withLock { $0.waiting -= 1 }
            if !finished { throw CocoaError(.fileReadUnknown) }
        }
        return try disk.read(path)
    }

    func needsDownload(_ path: String) -> Bool { state.withLock { $0.inCloud.contains(path) } }
    func stamp(of path: String) -> FileStamp? { disk.stamp(of: path) }
    func currentPath(of stamp: FileStamp) -> String? { disk.currentPath(of: stamp) }
    func contents(of folder: String) -> [DirectoryEntry] { disk.contents(of: folder) }
    func createFile(at path: String) throws { try disk.createFile(at: path) }
    func createFolder(at path: String) throws { try disk.createFolder(at: path) }
    func copy(_ path: String, to destination: String) throws { try disk.copy(path, to: destination) }
    func move(_ path: String, to destination: String) throws { try disk.move(path, to: destination) }
    func trash(_ path: String) throws { try disk.trash(path) }
}
