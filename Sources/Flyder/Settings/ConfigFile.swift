import AppKit
import FlyderCore

/// `~/.config/flyder/config.json` (F32).
@MainActor
enum ConfigFile {
    /// Tests and `make bench` run with their own session file; their config lives next
    /// to it, so they never read or create the real one.
    static let path: String = {
        let environment = ProcessInfo.processInfo.environment
        if let session = environment["FLYDER_SESSION_PATH"] {
            return ((session as NSString).deletingLastPathComponent as NSString).appendingPathComponent("config.json")
        }
        return NSHomeDirectory() + "/.config/flyder/config.json"
    }()

    /// Creates the file (with no overrides) if it doesn't exist yet.
    static func create() throws {
        guard !FileManager.default.fileExists(atPath: path) else { return }
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data("{\n}\n".utf8).write(to: URL(fileURLWithPath: path))
    }

    /// Reads and checks the file. A missing file means all defaults.
    static func load(_ path: String = path) -> Result<Config, ConfigError> {
        guard let data = FileManager.default.contents(atPath: path) else { return .success(Config()) }
        do throws(ConfigError) {
            let config = try Config.parse(data)
            if let family = config.editor.fontFamily, NSFont(name: family, size: 12) == nil {
                throw ConfigError(message: "There's no font named \"\(family)\". Use a name from Font Book, like \"Menlo\".")
            }
            let commands = Set(MenuCommands.all(in: NSApp.mainMenu).map(\.title))
            if let unknown = config.shortcuts.keys.sorted().first(where: { !commands.contains($0) }) {
                throw ConfigError(message: "There's no command named \"\(unknown)\". Use a name from the command palette (Cmd+Shift+P), like \"Edit: Move Line Up\".")
            }
            return .success(config)
        } catch {
            return .failure(error)
        }
    }
}
