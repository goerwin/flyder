import AppKit

/// An empty AppKit app that shows one blank window per launch or opened file:
/// the floor Flyder's cold and warm times are compared against.
@main
@MainActor
final class BenchBaseline: NSObject, NSApplicationDelegate {
    static let delegate = BenchBaseline()
    private var windows: [NSWindow] = []

    static func main() {
        NSApplication.shared.delegate = delegate
        NSApplication.shared.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if windows.isEmpty { showWindow() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        showWindow()
    }

    private func showWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 640),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()
        windows.append(window)
        guard let path = ProcessInfo.processInfo.environment["FLYDER_BENCH_FILE"] else { return }
        let line = Data("\(Date().timeIntervalSince1970)\n".utf8)
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: line)
        }
    }
}
