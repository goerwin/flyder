import Foundation

/// Keeps a week of versions of the files Flyder writes over, so their text can be restored.
/// Not thread-safe: the app calls it from one serial queue.
public struct VersionHistory: Sendable {
    let store: HistoryStore

    public init(store: HistoryStore) {
        self.store = store
    }

    /// Saves `text` as the newest version of the file at `path` (see `FileHistory.record`).
    public func record(_ text: String, of path: String, reason: FileVersion.Reason, at date: Date = .now) throws {
        guard text.utf8.count <= FileHistory.maxBytes else { return }
        var history = store.load(path) ?? FileHistory(path: path)
        guard let change = history.record(text, reason: reason, at: date) else { return }
        var removed = history.prune(now: date)
        let version: FileVersion
        switch change {
        case .added(let added): version = added
        case .replaced(let old, by: let new): version = new; removed.append(old)
        }
        // The text first, so the history never lists a version without it.
        try store.writeText(text, id: version.id, of: path)
        try store.save(history)
        store.removeTexts(removed.map(\.id), of: path)
    }

    /// Newest first.
    public func versions(of path: String) -> [FileVersion] {
        store.load(path)?.versions ?? []
    }

    public func text(of version: FileVersion, of path: String) -> String? {
        store.readText(version.id, of: path)
    }

    /// Every file with history, including files that no longer exist.
    public func files() -> [String] {
        store.loadAll().map(\.path).sorted()
    }

    /// After `path` (a file or folder) moved to `destination`, its history, or the history of
    /// the files inside it, follows.
    public func moved(_ path: String, to destination: String) throws {
        for history in store.loadAll() {
            if let newPath = PathMove.moved(history.path, from: path, to: destination) {
                try store.move(history.path, to: newPath)
            }
        }
    }

    /// Removes the versions older than a week, from every file.
    public func prune(now: Date = .now) throws {
        for var history in store.loadAll() {
            let removed = history.prune(now: now)
            guard !removed.isEmpty else { continue }
            try store.save(history)
            store.removeTexts(removed.map(\.id), of: history.path)
        }
    }
}
