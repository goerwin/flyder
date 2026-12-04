import Foundation

/// Watches one file through file coordination, which reports changes made by other apps and
/// by iCloud on other devices.
final class FileWatch: NSObject, NSFilePresenter, FileWatching, @unchecked Sendable {
    private let lock = NSLock()
    private var url: URL
    private let folder: URL
    private let onEvent: @Sendable (FileEvent) -> Void
    let presentedItemOperationQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    var presentedItemURL: URL? { lock.withLock { url } }

    init(_ url: URL, in folder: URL, onEvent: @escaping @Sendable (FileEvent) -> Void) {
        self.url = url
        self.folder = folder
        self.onEvent = onEvent
        super.init()
        NSFileCoordinator.addFilePresenter(self)
    }

    func stop() {
        NSFileCoordinator.removeFilePresenter(self)
    }

    func presentedItemDidChange() {
        onEvent(.changed)
    }

    func presentedItemDidMove(to newURL: URL) {
        lock.withLock { url = newURL }
        let root = folder.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        let moved = newURL.standardizedFileURL.resolvingSymlinksInPath().path
        onEvent(.moved(to: moved.hasPrefix(root) ? String(moved.dropFirst(root.count)) : nil))
    }

    func accommodatePresentedItemDeletion(completionHandler: @escaping @Sendable (Error?) -> Void) {
        onEvent(.deleted)
        completionHandler(nil)
    }
}

/// The folder's watches, so the app's own coordinated reads and writes name their watch and
/// aren't reported back to it.
final class FileWatches: @unchecked Sendable {
    private let lock = NSLock()
    private var watches: [URL: WeakWatch] = [:]

    private struct WeakWatch {
        weak var watch: FileWatch?
    }

    func add(_ watch: FileWatch, for url: URL) {
        lock.withLock {
            watches = watches.filter { $0.value.watch != nil }
            watches[url.standardizedFileURL] = WeakWatch(watch: watch)
        }
    }

    /// A coordinator that doesn't report to the watch on `url`.
    func coordinator(for url: URL) -> NSFileCoordinator {
        NSFileCoordinator(filePresenter: lock.withLock { watches[url.standardizedFileURL]?.watch })
    }
}
