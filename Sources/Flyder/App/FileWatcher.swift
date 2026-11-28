import CoreServices
import Foundation

/// Tells Flyder when something changes on disk (F23).
@MainActor
protocol FileWatcher: AnyObject {
    /// Watches `paths` and everything inside them, replacing what was watched before.
    /// An empty set stops watching. `onChange` gets the folders where something changed.
    func watch(_ paths: Set<String>, onChange: @escaping ([String]) -> Void)
}

/// One FSEvents stream for the whole app. It also reports when a watched folder
/// itself is renamed, moved or deleted.
@MainActor
final class FSEventsWatcher: FileWatcher {
    /// Changes are grouped for this long, so a save or `git checkout` is one callback.
    static let latency: CFTimeInterval = 0.15

    private var stream: FSEventStreamRef?
    private var paths: Set<String> = []
    private var onChange: (([String]) -> Void)?

    func watch(_ paths: Set<String>, onChange: @escaping ([String]) -> Void) {
        self.onChange = onChange
        guard paths != self.paths else { return }
        stop()
        self.paths = paths
        guard !paths.isEmpty else { return }
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<FSEventsWatcher>.fromOpaque(info).takeUnretainedValue()
            let changed = (unsafeBitCast(eventPaths, to: NSArray.self) as? [String]) ?? []
            MainActor.assumeIsolated { watcher.onChange?(Array(changed.prefix(count))) }
        }
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer
        guard let stream = FSEventStreamCreate(
            nil, callback, &context, Array(paths) as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), Self.latency, FSEventStreamCreateFlags(flags)
        ) else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    private func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        paths = []
    }
}
