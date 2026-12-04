import Foundation

/// What a folder holds: its files and its folders, as paths relative to it.
public struct FolderListing: Equatable, Sendable {
    public var files: [String]
    /// Every listed folder, empty ones included, so they aren't mistaken for gitignored ones.
    public var folders: [String]

    public init(files: [String], folders: [String]) {
        self.files = files
        self.folders = folders
    }
}

/// Lists the files and folders of a folder (port).
public protocol FileLister: Sendable {
    /// Lists dotfiles too, but never `.git` or `.DS_Store` (F29). Follows symbolic links,
    /// like VS Code.
    /// - Parameter includeIgnored: also list gitignored files and folders.
    func list(_ folder: String, includeIgnored: Bool) async throws -> FolderListing
}

#if os(macOS)
/// Lists files with `rg --files`, which applies git's ignore rules exactly (F30). It can't
/// list folders, so it only knows the ones holding files: empty folders look ignored.
public struct RipgrepFileLister: FileLister {
    public let executable: URL

    public init(executable: URL) {
        self.executable = executable
    }

    public func list(_ folder: String, includeIgnored: Bool) async throws -> FolderListing {
        var arguments = ["--files", "--hidden", "--no-require-git", "--follow", "--no-messages"] + FileTree.alwaysHidden.flatMap { ["--glob", "!\($0)"] }
        if includeIgnored { arguments.append("--no-ignore") }
        let lines = try await ProcessRunner.lines(executable, arguments: arguments, in: folder)
        let files = lines.map { $0.hasPrefix("./") ? String($0.dropFirst(2)) : $0 }
        return FolderListing(files: files, folders: Array(Set(files.flatMap(FileTree.ancestors(of:)))))
    }
}

/// Lists files with `fd` (F30), an alternative to `rg --files` with the same ignore rules.
public struct FdFileLister: FileLister {
    public let executable: URL

    public init(executable: URL) {
        self.executable = executable
    }

    public func list(_ folder: String, includeIgnored: Bool) async throws -> FolderListing {
        var arguments = ["--type", "file", "--type", "directory", "--hidden", "--no-require-git", "--follow", "--color", "never", "--strip-cwd-prefix=always"]
        arguments += FileTree.alwaysHidden.flatMap { ["--exclude", $0] }
        if includeIgnored { arguments.append("--no-ignore") }
        var listing = FolderListing(files: [], folders: [])
        // fd ends folders with "/".
        for line in try await ProcessRunner.lines(executable, arguments: arguments, in: folder) {
            if line.hasSuffix("/") { listing.folders.append(String(line.dropLast())) } else { listing.files.append(line) }
        }
        return listing
    }
}
#endif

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

/// Lists a folder with `FileManager`, for where `rg` and `fd` can't run (iOS). It doesn't
/// know git's ignore rules, so it lists everything but `.git` and `.DS_Store`, and
/// `includeIgnored` changes nothing. Symbolic links are skipped.
public struct FileManagerFileLister: FileLister {
    public init() {}

    public func list(_ folder: String, includeIgnored: Bool) async throws -> FolderListing {
        guard let entries = FileManager.default.enumerator(atPath: folder) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: folder])
        }
        var listing = FolderListing(files: [], folders: [])
        while let path = entries.nextObject() as? String {
            let type = entries.fileAttributes?[.type] as? FileAttributeType
            if FileTree.alwaysHidden.contains((path as NSString).lastPathComponent) {
                if type == .typeDirectory { entries.skipDescendants() }
                continue
            }
            switch type {
            case .typeDirectory: listing.folders.append(path)
            case .typeRegular: listing.files.append(path)
            default: break
            }
        }
        return listing
    }
}
