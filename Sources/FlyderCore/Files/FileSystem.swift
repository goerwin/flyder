import Foundation

/// File operations from the sidebar (F26) and change tracking (F23), as a port so tests can use a fake.
public protocol FileSystem: Sendable {
    /// Nil if nothing is at `path`. Follows symlinks.
    func stamp(of path: String) -> FileStamp?
    /// Where the stamped file or folder is now, even after a rename or move. Nil if it's gone.
    func currentPath(of stamp: FileStamp) -> String?
    /// What's directly inside a folder (empty if it can't be read).
    func contents(of folder: String) -> [DirectoryEntry]
    /// A file's bytes. Takes seconds when `needsDownload`.
    func read(_ path: String) throws -> Data
    /// Kept only in iCloud: reading it downloads it first.
    func needsDownload(_ path: String) -> Bool
    /// Creates an empty file. Fails if something already exists there.
    func createFile(at path: String) throws
    /// Creates an empty folder. Fails if something already exists there.
    func createFolder(at path: String) throws
    /// Copies a file or folder. Fails if the destination already exists.
    func copy(_ path: String, to destination: String) throws
    /// Renames or moves. Fails if the destination already exists.
    func move(_ path: String, to destination: String) throws
    /// Moves to the Trash, so it can be put back.
    func trash(_ path: String) throws
}

public struct LocalFileSystem: FileSystem {
    public init() {}

    public func stamp(of path: String) -> FileStamp? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        let modified = Int64(info.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(info.st_mtimespec.tv_nsec)
        return FileStamp(
            device: info.st_dev, fileNumber: info.st_ino, modified: modified, size: info.st_size, isFolder: info.st_mode & S_IFMT == S_IFDIR
        )
    }

    public func contents(of folder: String) -> [DirectoryEntry] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: folder), includingPropertiesForKeys: [.isDirectoryKey]
        )) ?? []
        return urls.map { url in
            DirectoryEntry(name: url.lastPathComponent, isFolder: (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true)
        }
    }

    /// A plain read, never memory-mapped: mapping a file in iCloud Drive blocked for up to a second.
    public func read(_ path: String) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: path))
    }

    public func needsDownload(_ path: String) -> Bool {
        var info = stat()
        return stat(path, &info) == 0 && info.st_flags & UInt32(SF_DATALESS) != 0
    }

    public func currentPath(of stamp: FileStamp) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        var volume = fsid_t(val: (stamp.device, 0))
        guard fsgetpath(&buffer, buffer.count, &volume, stamp.fileNumber) >= 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    public func createFile(at path: String) throws {
        try Data().write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
    }

    public func createFolder(at path: String) throws {
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
    }

    public func copy(_ path: String, to destination: String) throws {
        try FileManager.default.copyItem(atPath: path, toPath: destination)
    }

    public func move(_ path: String, to destination: String) throws {
        let manager = FileManager.default
        // Changing only the case ("a.md" -> "A.md") on a case-insensitive disk looks like
        // "already exists", so go through a temporary name.
        if path.lowercased() == destination.lowercased(), path != destination {
            let temporary = path + ".flyder-rename-\(UUID().uuidString)"
            try manager.moveItem(atPath: path, toPath: temporary)
            try manager.moveItem(atPath: temporary, toPath: destination)
        } else {
            try manager.moveItem(atPath: path, toPath: destination)
        }
    }

    public func trash(_ path: String) throws {
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
    }
}

public enum FileNaming {
    public enum Invalid: Error, Equatable, LocalizedError {
        case empty, reserved, containsSlash

        public var errorDescription: String? {
            switch self {
            case .empty: "The name can't be empty."
            case .reserved: "\".\" and \"..\" can't be used as names."
            case .containsSlash: "The name can't contain \"/\"."
            }
        }
    }

    /// The name with surrounding spaces removed, if it's a valid file name.
    public static func validate(_ name: String) throws(Invalid) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw .empty }
        if name == "." || name == ".." { throw .reserved }
        if name.contains("/") { throw .containsSlash }
        return name
    }

    /// `name` if it's free, or the first free "name 2.md", "name 3.md"...
    public static func freeName(_ name: String, isTaken: (String) -> Bool) -> String {
        guard isTaken(name) else { return name }
        let stem = (name as NSString).deletingPathExtension
        // A dotfile like ".env" has no extension: its whole name is the stem.
        let (base, ext) = stem.isEmpty || stem == name ? (name, "") : (stem, "." + (name as NSString).pathExtension)
        var number = 2
        while isTaken(base + " \(number)" + ext) { number += 1 }
        return base + " \(number)" + ext
    }

    /// A free name for a copy of `name`, like Finder: "notes copy.md", then "notes copy 2.md".
    public static func copyName(of name: String, isTaken: (String) -> Bool) -> String {
        let stem = (name as NSString).deletingPathExtension
        let suffix = (name as NSString).pathExtension.isEmpty ? "" : "." + (name as NSString).pathExtension
        // A dotfile like ".env" has no extension: its whole name is the stem.
        let (base, ext) = stem.isEmpty ? (name, "") : (stem, suffix)
        var number = 1
        while true {
            let candidate = base + (number == 1 ? " copy" : " copy \(number)") + ext
            if !isTaken(candidate) { return candidate }
            number += 1
        }
    }
}

public enum PathMove {
    /// The path typed in "Move..." for the item at `path`: "~" is the home folder, and a
    /// relative path starts at the item's folder. "..", "." and trailing slashes are resolved.
    public static func destination(typed: String, from path: String, home: String = NSHomeDirectory()) throws(FileNaming.Invalid) -> String {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty { throw .empty }
        let absolute = if typed == "~" || typed.hasPrefix("~/") {
            home + typed.dropFirst()
        } else if typed.hasPrefix("/") {
            typed
        } else {
            ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(typed)
        }
        // Resolves "..", "." and "//" without touching the disk (symlinks stay as typed).
        var parts: [Substring] = []
        for part in absolute.split(separator: "/") where part != "." {
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        if parts.isEmpty { throw .reserved }
        return "/" + parts.joined(separator: "/")
    }

    /// Where `path` ends up after `source` moved to `destination`: the new path if `path`
    /// is `source` or inside it (a renamed folder), otherwise nil.
    public static func moved(_ path: String, from source: String, to destination: String) -> String? {
        if path == source { return destination }
        return DisplayPath.relative(path, to: source).map { destination + "/" + $0 }
    }

    /// Whether `path` is `item` or inside it, so moving or trashing `item` takes it along.
    public static func isAffected(_ path: String, by item: String) -> Bool {
        path == item || DisplayPath.relative(path, to: item) != nil
    }
}
