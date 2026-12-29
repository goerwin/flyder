import AppKit

/// Measures the F1 speed targets. Files are opened through NSWorkspace, the way Alfred and Finder do.
/// Usage: FlyderBench <Flyder.app> <BenchBaseline.app>
@main
struct FlyderBench {
    static let runs = 10
    static let sessionFolder = FileManager.default.temporaryDirectory.appending(path: "flyder-bench-sessions")
    static let warmOverBaselineTargetMs = 20.0
    /// macOS itself takes ~20ms longer to hand a file to a hidden app.
    static let hiddenOverBaselineTargetMs = 35.0
    static let coldOverBaselineTargetMs = 100.0

    static func main() throws {
        let flyder = URL(fileURLWithPath: CommandLine.arguments[1])
        let baseline = URL(fileURLWithPath: CommandLine.arguments[2])
        let cli = flyder.appending(path: "Contents/MacOS/flyder-cli")
        let work = FileManager.default.temporaryDirectory.appending(path: "flyder-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let files = try (0...(runs * 3)).map { index in
            let file = work.appending(path: "note-\(index).md")
            try ("# Note\n\n" + String(repeating: "Some text for the benchmark.\n", count: 200)).write(to: file, atomically: true, encoding: .utf8)
            return file
        }

        let baselineCold = (0..<runs).map { run in coldLaunch(baseline, file: nil, mark: work.appending(path: "baseline-cold-\(run)")) }
        let flyderCold = (0..<runs).map { run in coldLaunch(flyder, file: files[0], mark: work.appending(path: "cold-\(run)")) }
        let baselineWarm = warmOpens(baseline, files: Array(files[1...runs]), mark: work.appending(path: "baseline-warm")) { file in
            _ = open(baseline, file: file, environment: [:])
        }
        let flyderWarm = warmOpens(flyder, files: Array(files[1...runs]), mark: work.appending(path: "warm")) { file in
            _ = open(flyder, file: file, environment: [:])
        }
        // Hidden like a user does it, with Cmd+Q; the pause lets Flyder finish hiding.
        let flyderHidden = warmOpens(flyder, files: Array(files[(runs * 2 + 1)...]), mark: work.appending(path: "hidden"), before: { hide(flyder) }) { file in
            _ = open(flyder, file: file, environment: [:])
        }
        let flyderCLI = warmOpens(flyder, files: Array(files[(runs + 1)...(runs * 2)]), mark: work.appending(path: "cli")) { file in
            let process = try! Process.run(cli, arguments: [file.path])
            process.waitUntilExit()
        }
        quit(baseline)
        quit(flyder)

        let coldDelta = median(flyderCold) - median(baselineCold)
        let warmDelta = median(flyderWarm) - median(baselineWarm)
        let hiddenDelta = median(flyderHidden) - median(baselineWarm)
        print(row("empty app, cold", baselineCold, ""))
        print(row("Flyder, cold", flyderCold, String(format: "+%.0fms over empty app (target <+%.0fms) %@", coldDelta, coldOverBaselineTargetMs, verdict(coldDelta <= coldOverBaselineTargetMs))))
        print(row("empty app, warm open", baselineWarm, ""))
        print(row("Flyder, warm open", flyderWarm, String(format: "+%.0fms over empty app (target <+%.0fms) %@", warmDelta, warmOverBaselineTargetMs, verdict(warmDelta <= warmOverBaselineTargetMs))))
        print(row("Flyder, hidden open", flyderHidden, String(format: "+%.0fms over empty app (target <+%.0fms) %@", hiddenDelta, hiddenOverBaselineTargetMs, verdict(hiddenDelta <= hiddenOverBaselineTargetMs))))
        print(row("Flyder, warm via CLI", flyderCLI, ""))
        exit(coldDelta <= coldOverBaselineTargetMs && warmDelta <= warmOverBaselineTargetMs && hiddenDelta <= hiddenOverBaselineTargetMs ? 0 : 1)
    }

    /// Launches the app once, then returns seconds from each `request` until its window is ready.
    /// `before` runs ahead of each request, untimed.
    static func warmOpens(_ app: URL, files: [URL], mark: URL, before: () -> Void = {}, request: (URL) -> Void) -> [Double] {
        _ = coldLaunch(app, file: nil, mark: mark)
        return files.enumerated().map { index, file in
            before()
            let start = Date().timeIntervalSince1970
            request(file)
            return waitForLine(index + 2, in: mark) - start
        }
    }

    /// Starts the app from not running and returns seconds until its first window is ready.
    static func coldLaunch(_ app: URL, file: URL?, mark: URL) -> Double {
        quit(app)
        let start = open(app, file: file, environment: ["FLYDER_BENCH_FILE": mark.path])
        return waitForLine(1, in: mark) - start
    }

    static func open(_ app: URL, file: URL?, environment: [String: String]) -> Double {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.environment = environment
        // A fresh session per launch, so runs don't restore each other's tabs (or the real session).
        if !environment.isEmpty {
            configuration.environment["FLYDER_SESSION_PATH"] = sessionFolder.appending(path: "\(UUID().uuidString).json").path
        }
        let start = Date().timeIntervalSince1970
        if let file {
            NSWorkspace.shared.open([file], withApplicationAt: app, configuration: configuration)
        } else {
            NSWorkspace.shared.openApplication(at: app, configuration: configuration)
        }
        return start
    }

    /// Presses Cmd+Q in the app. Needs Accessibility permission for the terminal, like SwitchBench.
    static func hide(_ app: URL) {
        guard let id = Bundle(url: app)?.bundleIdentifier,
              let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { return }
        spin(0.3)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 12, keyDown: isDown)
            event?.flags = .maskCommand
            event?.postToPid(running.processIdentifier)
        }
        let deadline = Date().addingTimeInterval(3)
        while running.activationPolicy != .accessory {
            guard Date() < deadline else {
                FileHandle.standardError.write(Data("Cmd+Q didn't hide the app\n".utf8))
                exit(2)
            }
            spin(0.01)
        }
        spin(0.5)
    }

    static func quit(_ app: URL) {
        guard let id = Bundle(url: app)?.bundleIdentifier else { return }
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
            running.forceTerminate()
            while !running.isTerminated { spin(0.01) }
        }
        spin(0.5)
    }

    /// Returns the ready time (first value) of line `number` in the mark file.
    static func waitForLine(_ number: Int, in mark: URL) -> Double {
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            let lines = ((try? String(contentsOf: mark, encoding: .utf8)) ?? "").split(separator: "\n")
            if lines.count >= number, let ready = Double(lines[number - 1].split(separator: " ")[0]) {
                return ready
            }
            spin(0.0005)
        }
        FileHandle.standardError.write(Data("timed out waiting for \(mark.lastPathComponent) line \(number)\n".utf8))
        exit(2)
    }

    static func spin(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    static func median(_ samples: [Double]) -> Double {
        let sorted = samples.sorted()
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2 * 1000
    }

    static func row(_ name: String, _ samples: [Double], _ note: String) -> String {
        let p90 = samples.sorted()[Int(Double(samples.count) * 0.9) - 1] * 1000
        return name.padding(toLength: 22, withPad: " ", startingAt: 0)
            + String(format: "median %5.0fms  p90 %5.0fms  ", median(samples), p90) + note
    }

    static func verdict(_ pass: Bool) -> String { pass ? "PASS" : "FAIL" }
}
