import Darwin
import Foundation

/// Measures how long a launch takes to show the last file's text (the plan's 400 ms target).
/// Prints only when launched with FLYDER_MEASURE_LAUNCH=1, e.g. through
/// `xcrun devicectl device process launch --console --environment-variables`.
enum LaunchTiming {
    @MainActor private static var hasReported = false

    /// The first file's text is on screen.
    @MainActor
    static func textShown() {
        guard !hasReported else { return }
        hasReported = true
        guard ProcessInfo.processInfo.environment["FLYDER_MEASURE_LAUNCH"] == "1", let start = processStart() else { return }
        print("FLYDER_LAUNCH_MS \(Int(Date().timeIntervalSince(start) * 1000))")
    }

    private static func processStart() -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return nil }
        let time = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000)
    }
}
