import Foundation

/// Which file is at a path (this survives renames and moves on the same disk), and
/// when it last changed.
public struct FileStamp: Equatable, Sendable {
    public var device: Int32
    public var fileNumber: UInt64
    /// Modification time in nanoseconds.
    public var modified: Int64
    public var size: Int64
    public var isFolder: Bool

    public init(device: Int32, fileNumber: UInt64, modified: Int64, size: Int64, isFolder: Bool = false) {
        self.device = device
        self.fileNumber = fileNumber
        self.modified = modified
        self.size = size
        self.isFolder = isFolder
    }

    public func isSameFile(as other: FileStamp) -> Bool {
        device == other.device && fileNumber == other.fileNumber
    }
}

/// What happened on disk to a file or folder since it was stamped (F23).
public enum DiskChange: Equatable, Sendable {
    case unchanged
    /// Edited, or replaced by another file (e.g. saved by another editor or `git checkout`).
    case modified(FileStamp)
    case moved(to: String)
    /// Deleted or moved to the Trash.
    case deleted
}

public enum DiskCheck {
    public static func change(of path: String, known: FileStamp, in fileSystem: FileSystem) -> DiskChange {
        if let current = fileSystem.stamp(of: path) {
            // A rename that only changes letter case keeps the old path working on
            // case-insensitive disks, so ask for the file's real name.
            if current.isSameFile(as: known), let real = fileSystem.currentPath(of: known),
               case let name = (real as NSString).lastPathComponent,
               name != (path as NSString).lastPathComponent,
               name.lowercased() == (path as NSString).lastPathComponent.lowercased() {
                return .moved(to: ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(name))
            }
            return current == known ? .unchanged : .modified(current)
        }
        guard let moved = fileSystem.currentPath(of: known), !isInTrash(moved) else { return .deleted }
        return .moved(to: moved)
    }

    static func isInTrash(_ path: String) -> Bool {
        path.contains("/.Trash/") || path.contains("/.Trashes/")
    }
}
