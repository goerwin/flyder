import AppKit

/// Used by `make bench`: when `FLYDER_BENCH_SWITCH_FILE` is set, appends one line per file
/// opened from the sidebar: milliseconds from the click to the frame that shows it, then the file.
@MainActor
enum SwitchBenchmark {
    private static let path = ProcessInfo.processInfo.environment["FLYDER_BENCH_SWITCH_FILE"]

    /// The current event's time, when measuring.
    static var eventTime: TimeInterval? { path == nil ? nil : NSApp.currentEvent?.timestamp }

    /// Records the time once the changes made in this run loop pass are on screen.
    static func markShown(_ file: String, since eventTime: TimeInterval?) {
        guard let path, let eventTime else { return }
        CATransaction.setCompletionBlock {
            let milliseconds = (ProcessInfo.processInfo.systemUptime - eventTime) * 1000
            BenchmarkLog.append(String(format: "%.2f\t%@", milliseconds, file), to: path)
        }
    }
}
