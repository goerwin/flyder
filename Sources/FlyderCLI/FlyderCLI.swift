import AppKit
import FlyderCore

@main
struct FlyderCLI {
    static let bundleIdentifier = "com.goerwin.Flyder"
    static let usage = "Usage: flyder [folder] [file ...]"

    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.contains("-h") || arguments.contains("--help") {
            print(usage)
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

        guard let app = appURL() else {
            printError("flyder: Flyder.app not found")
            exit(1)
        }
        // NSWorkspace instead of /usr/bin/open: spawning `open` adds ~110ms.
        let configuration = NSWorkspace.OpenConfiguration()
        let urls = request.paths.map { URL(fileURLWithPath: $0) }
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
        done.wait()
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
