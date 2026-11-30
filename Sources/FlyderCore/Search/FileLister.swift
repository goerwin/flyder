import Foundation

/// Lists the files of a folder (port). Paths are relative to the folder.
public protocol FileLister: Sendable {
    /// Lists dotfiles too, but never `.git` or `.DS_Store` (F29).
    /// - Parameter includeIgnored: also list gitignored files.
    func files(in folder: String, includeIgnored: Bool) async throws -> [String]
}

/// Lists files with `rg --files`, which applies git's ignore rules exactly (F30).
public struct RipgrepFileLister: FileLister {
    public let executable: URL

    public init(executable: URL) {
        self.executable = executable
    }

    public func files(in folder: String, includeIgnored: Bool) async throws -> [String] {
        var arguments = ["--files", "--hidden", "--no-require-git"] + FileTree.alwaysHidden.flatMap { ["--glob", "!\($0)"] }
        if includeIgnored { arguments.append("--no-ignore") }
        let lines = try await ProcessRunner.lines(executable, arguments: arguments, in: folder)
        return lines.map { $0.hasPrefix("./") ? String($0.dropFirst(2)) : $0 }
    }
}

/// Lists files with `fd` (F30), an alternative to `rg --files` with the same ignore rules.
public struct FdFileLister: FileLister {
    public let executable: URL

    public init(executable: URL) {
        self.executable = executable
    }

    public func files(in folder: String, includeIgnored: Bool) async throws -> [String] {
        var arguments = ["--type", "file", "--hidden", "--no-require-git", "--color", "never", "--strip-cwd-prefix=always"]
        arguments += FileTree.alwaysHidden.flatMap { ["--exclude", $0] }
        if includeIgnored { arguments.append("--no-ignore") }
        return try await ProcessRunner.lines(executable, arguments: arguments, in: folder)
    }
}

/// Finds command-line tools like `fd` or `fzf`. Apps opened from Finder or Alfred
/// don't get the shell's PATH, so Homebrew's folders are checked too.
public enum ExternalTool {
    public static func find(_ name: String, path: String? = ProcessInfo.processInfo.environment["PATH"]) -> URL? {
        let folders = (path ?? "").split(separator: ":").map(String.init) + ["/opt/homebrew/bin", "/usr/local/bin"]
        return folders.lazy
            .map { URL(fileURLWithPath: $0).appending(path: name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}
