import Darwin
import Foundation

/// Used by `make bench`: when `FLYDER_BENCH_FILE` is set, appends one line per
/// editor window that becomes ready to type in: "<ready time> <process start time>".
enum LaunchBenchmark {
    private static let path = ProcessInfo.processInfo.environment["FLYDER_BENCH_FILE"]

    static func markWindowReady() {
        guard let path else { return }
        BenchmarkLog.append("\(Date().timeIntervalSince1970) \(processStartTime())", to: path)
    }

    private static func processStartTime() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return 0 }
        let start = info.kp_proc.p_un.__p_starttime
        return Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
    }
}

/// The files `make bench` reads: one measurement per line.
enum BenchmarkLog {
    static func append(_ line: String, to path: String) {
        let data = Data((line + "\n").utf8)
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: data)
        }
    }
}
