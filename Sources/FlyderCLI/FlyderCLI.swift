import AppKit
import FlyderCore

@main
struct FlyderCLI {
    static let bundleIdentifier = "com.goerwin.Flyder"
    static let usage = """
        Usage: flyder [folder] [file ...]
               flyder --quit    Quit Flyder completely
        """

    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.contains("-h") || arguments.contains("--help") {
            print(usage)
            return
        }
        if arguments == ["--quit"] {
            _ = send(.quit)
            return
        }

        let request: OpenRequest
        do {
            request = try OpenRequest.resolve(
                arguments: arguments,
                currentDirectory: FileManager.default.currentDirectoryPath,
                exists: { FileManager.default.fileExists(atPath: $0) }
            )
        } catch {
            if case .missingPaths(let paths) = error {
                paths.forEach { printError("flyder: no such file or directory: \($0)") }
            }
            exit(1)
        }

        if send(.open(request.paths)) { return }
        launch(paths: request.paths)
    }

    /// Sends the message to a running Flyder. Returns false when it isn't running.
    static func send(_ message: OpenMessage) -> Bool {
        guard let port = CFMessagePortCreateRemote(nil, OpenMessage.portName as CFString) else { return false }
        return CFMessagePortSendRequest(port, 0, message.data as CFData, 1, 0, nil, nil) == kCFMessagePortSuccess
    }

    /// Starts Flyder with the paths. NSWorkspace, not /usr/bin/open, which adds ~110ms.
    static func launch(paths: [String]) {
        guard let app = appURL() else {
            printError("flyder: Flyder.app not found")
            exit(1)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        // A test or benchmark session (see ConfigFile.path) carries over to the app it starts:
        // without it, the app would open the real session, and macOS would start a second copy
        // next to one still launching with that variable.
        if let session = ProcessInfo.processInfo.environment["FLYDER_SESSION_PATH"] {
            configuration.environment = ["FLYDER_SESSION_PATH": session]
        }
        let urls = paths.map { URL(fileURLWithPath: $0) }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var failure: Error?
        let completion: @Sendable (NSRunningApplication?, Error?) -> Void = { _, error in
            failure = error
            done.signal()
        }
        if urls.isEmpty {
            NSWorkspace.shared.openApplication(at: app, configuration: configuration, completionHandler: completion)
        } else {
            NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: configuration, completionHandler: completion)
        }
        // LaunchServices was seen never answering. Without a limit the CLI hung for good, and
        // Alfred, which runs a workflow's script one at a time, queued every later open behind it.
        if done.wait(timeout: .now() + 10) == .timedOut {
            printError("flyder: Flyder didn't open within 10 seconds")
            exit(1)
        }
        if let failure {
            printError("flyder: \(failure.localizedDescription)")
            exit(1)
        }
    }

    /// The app bundle this CLI ships in (it's symlinked from ~/.local/bin), else the registered one.
    static func appURL() -> URL? {
        guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        let bundle = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        if bundle.pathExtension == "app" { return bundle }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    static func printError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
