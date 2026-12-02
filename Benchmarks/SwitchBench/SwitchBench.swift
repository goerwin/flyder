import AppKit
import ApplicationServices

/// Measures how fast a file shows after clicking it in the sidebar: real clicks on a
/// notes-like folder, timed inside Flyder from the click to the frame that shows the file.
/// Needs Accessibility and input-posting permission for the terminal.
/// Usage: SwitchBench <Flyder.app> [folder to use instead of generated notes]
@main
struct SwitchBench {
    static let notes = 40
    static let clickInterval = 0.12
    /// Two frames at 60Hz, counted from the click itself (macOS takes a few ms to deliver it).
    static let p90TargetMs = 33.0

    static func main() throws {
        let app = URL(fileURLWithPath: CommandLine.arguments[1])
        let work = FileManager.default.temporaryDirectory.appending(path: "flyder-switch-\(UUID().uuidString)")
        let given = CommandLine.arguments.count > 2 ? URL(fileURLWithPath: CommandLine.arguments[2]) : nil
        let folder = given ?? work.appending(path: "notes")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        for index in 0..<(given == nil ? notes : 0) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try note(lines: 40 + index * 12).write(to: folder.appending(path: String(format: "note-%02d.md", index)), atomically: true, encoding: .utf8)
        }
        let mark = work.appending(path: "switch.txt")

        quit(app)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.environment = [
            "FLYDER_BENCH_SWITCH_FILE": mark.path,
            "FLYDER_SESSION_PATH": work.appending(path: "session.json").path
        ]
        configuration.arguments = []
        var running: NSRunningApplication?
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { app, _ in running = app }
        while running == nil { spin(0.05) }
        spin(1.5)
        let cli = Process()
        cli.executableURL = app.appending(path: "Contents/MacOS/flyder-cli")
        cli.arguments = [folder.path]
        try cli.run()
        cli.waitUntilExit()
        spin(1.5)
        running?.activate()
        spin(0.5)

        let rows = rowCenters(pid: running!.processIdentifier)
        guard rows.count >= 10 else { fail("found \(rows.count) sidebar rows") }
        // Down the list and back up, so every click opens a different file.
        let order = Array(rows.indices) + Array(rows.indices.reversed().dropFirst())
        for index in order {
            click(rows[index])
            spin(clickInterval)
        }
        spin(1.0)
        quit(app)

        let lines = ((try? String(contentsOf: mark, encoding: .utf8)) ?? "").split(separator: "\n")
        let clicks = lines.compactMap { line -> (ms: Double, file: Substring)? in
            let fields = line.split(separator: "\t", maxSplits: 1)
            return Double(fields[0]).map { ($0, fields.count > 1 ? fields[1] : "") }
        }
        let samples = clicks.map(\.ms)
        guard !samples.isEmpty else { fail("no samples recorded") }
        // The slowest clicks, with their files, to tell what makes them slow.
        for click in clicks.sorted(by: { $0.ms > $1.ms }).prefix(5) { print(String(format: "  %7.1fms  %@", click.ms, String(click.file))) }
        let sorted = samples.sorted()
        let p90 = sorted[max(Int(Double(sorted.count) * 0.9) - 1, 0)]
        print(String(
            format: "sidebar click -> shown  %d clicks  median %.1fms  p90 %.1fms  worst %.1fms  (target p90 <%.0fms) %@",
            samples.count, sorted[sorted.count / 2], p90, sorted.last!, p90TargetMs, p90 <= p90TargetMs ? "PASS" : "FAIL"
        ))
        try? FileManager.default.removeItem(at: work)
        exit(p90 <= p90TargetMs ? 0 : 1)
    }

    /// A Markdown note like real ones: headings, lists, links, code and plain paragraphs.
    static func note(lines: Int) -> String {
        let pieces = [
            "## Section", "- [ ] something to do with a [link](https://example.com)", "- item with `inline code`",
            "Plain paragraph text that goes on for a while, like real notes usually do.", "> a quote", "**bold** and *italic*", ""
        ]
        return "# Note\n\n" + (0..<lines).map { pieces[$0 % pieces.count] }.joined(separator: "\n") + "\n"
    }

    /// Screen centers of the sidebar's visible rows, top to bottom.
    static func rowCenters(pid: pid_t) -> [CGPoint] {
        let app = AXUIElementCreateApplication(pid)
        guard let window: AXUIElement = attribute(app, kAXFocusedWindowAttribute),
              let outline = find(role: kAXOutlineRole, in: window),
              let rows: [AXUIElement] = attribute(outline, kAXRowsAttribute),
              let scroll: AXUIElement = attribute(outline, kAXParentAttribute),
              let scrollFrame = frame(scroll) else { return [] }
        return rows.compactMap(frame).filter { scrollFrame.contains(CGPoint(x: $0.midX, y: $0.minY + 2)) && scrollFrame.contains(CGPoint(x: $0.midX, y: $0.maxY - 2)) }
            .map { CGPoint(x: $0.minX + 80, y: $0.midY) }
    }

    static func find(role: String, in element: AXUIElement) -> AXUIElement? {
        if (attribute(element, kAXRoleAttribute) as String?) == role { return element }
        for child in (attribute(element, kAXChildrenAttribute) as [AXUIElement]?) ?? [] {
            if let found = find(role: role, in: child) { return found }
        }
        return nil
    }

    static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    static func frame(_ element: AXUIElement) -> CGRect? {
        guard let position: AXValue = attribute(element, kAXPositionAttribute),
              let size: AXValue = attribute(element, kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero, extent = CGSize.zero
        AXValueGetValue(position, .cgPoint, &point)
        AXValueGetValue(size, .cgSize, &extent)
        return CGRect(origin: point, size: extent)
    }

    static func click(_ point: CGPoint) {
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        }
    }

    static func quit(_ app: URL) {
        guard let id = Bundle(url: app)?.bundleIdentifier else { return }
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
            running.forceTerminate()
            while !running.isTerminated { spin(0.01) }
        }
    }

    static func spin(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("SwitchBench: \(message)\n".utf8))
        exit(2)
    }
}
