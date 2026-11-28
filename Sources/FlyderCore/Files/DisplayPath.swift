import Foundation

/// How paths are shown to the user: relative to the window's folder when inside it,
/// otherwise the full path with the home folder shortened to `~`.
public enum DisplayPath {
    /// `path` relative to `folder`, or nil if it's not inside it.
    public static func relative(_ path: String, to folder: String) -> String? {
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : nil
    }

    public static func string(for path: String, folder: String?, home: String = NSHomeDirectory()) -> String {
        if let folder, let relative = relative(path, to: folder) { return relative }
        if let relative = relative(path, to: home) { return "~/" + relative }
        return path
    }
}
