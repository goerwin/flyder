import Foundation

/// Keeps file versions off the main thread: saving stays as fast as before. One serial queue
/// keeps the writes in order.
public final class HistoryWriter: Sendable {
    private let history: VersionHistory
    private let queue = DispatchQueue(label: "com.goerwin.Flyder.history", qos: .utility)

    public init(store: HistoryStore) {
        history = VersionHistory(store: store)
    }

    public func record(_ text: String, of path: String, reason: FileVersion.Reason) {
        let date = Date.now
        queue.async { [history] in
            do {
                try history.record(text, of: path, reason: reason, at: date)
            } catch {
                NSLog("Flyder: could not keep a version of \(path): \(error)")
            }
        }
    }

    public func moved(_ path: String, to destination: String) {
        queue.async { [history] in
            do {
                try history.moved(path, to: destination)
            } catch {
                NSLog("Flyder: could not move the history of \(path): \(error)")
            }
        }
    }

    /// Deletes versions older than a week, a few seconds after launch so it never slows it down.
    public func pruneSoon() {
        queue.asyncAfter(deadline: .now() + 5) { [history] in try? history.prune() }
    }

    /// Newest first.
    public func versions(of path: String) -> [FileVersion] {
        queue.sync { history.versions(of: path) }
    }

    public func text(of version: FileVersion, of path: String) -> String? {
        queue.sync { history.text(of: version, of: path) }
    }

    /// Every file with history, including files that no longer exist.
    public func files() -> [String] {
        queue.sync { history.files() }
    }

    /// Waits until everything recorded so far is on disk.
    public func flush() {
        queue.sync {}
    }
}
