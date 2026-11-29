import Foundation
import FlyderCore
import Synchronization

/// Writes the session off the main thread (F2): first the backups of unsaved text that
/// changed, then the session file that refers to them, then removes backups no longer used.
/// One serial queue keeps the writes in order. Nothing is written when nothing changed: a
/// write is a change on disk, and a window showing the session's folder would save again.
final class SessionWriter: Sendable {
    private let store: SessionStore
    private let queue = DispatchQueue(label: "com.goerwin.Flyder.session", qos: .utility)
    private let written = Mutex<Session?>(nil)

    init(store: SessionStore) {
        self.store = store
    }

    /// - Parameters:
    ///   - backups: unsaved text to write, by backup id. Tabs whose text didn't change since
    ///     their last backup aren't included.
    ///   - wait: true when quitting or hiding, so everything is on disk before returning.
    func save(_ session: Session, backups: [UUID: String], wait: Bool) {
        let store = store
        let work: @Sendable () -> Void = { [self] in
            guard !backups.isEmpty || written.withLock({ $0 }) != session else { return }
            do {
                for (id, text) in backups { try store.writeBackup(id, text: text) }
                try store.save(session)
                written.withLock { $0 = session }
                store.removeBackups(except: session.backupIDs)
            } catch {
                // The previous session (and its backups) stay as they were.
                NSLog("Flyder: could not save session: \(error)")
            }
        }
        if wait { queue.sync(execute: work) } else { queue.async(execute: work) }
    }
}
