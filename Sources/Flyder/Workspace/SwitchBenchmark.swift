import AppKit

/// Used by `make bench`: when `FLYDER_BENCH_SWITCH_FILE` is set, appends one line per file
/// opened from the sidebar: milliseconds from the click to the frame that shows it.
@MainActor
enum SwitchBenchmark {
    private static let path = ProcessInfo.processInfo.environment["FLYDER_BENCH_SWITCH_FILE"]

    /// The current event's time, when measuring.
    static var eventTime: TimeInterval? { path == nil ? nil : NSApp.currentEvent?.timestamp }

    /// Records the time once the changes made in this run loop pass are on screen.
    static func markShown(since eventTime: TimeInterval?) {
        guard let path, let eventTime else { return }
        CATransaction.setCompletionBlock {
            let milliseconds = (ProcessInfo.processInfo.systemUptime - eventTime) * 1000
            let line = Data(String(format: "%.2f\n", milliseconds).utf8)
            if let handle = FileHandle(forWritingAtPath: path) {
                handle.seekToEndOfFile()
                handle.write(line)
                try? handle.close()
            } else {
                FileManager.default.createFile(atPath: path, contents: line)
            }
        }
    }
}
