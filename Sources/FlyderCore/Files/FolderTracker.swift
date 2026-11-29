import Foundation

/// A window's folder on disk (F23): the window follows it when it's renamed or moved, and
/// says so while it's deleted or in the Trash.
public struct FolderTracker: Sendable {
    public enum Change: Equatable, Sendable {
        /// Renamed or moved; `folder` is the new path.
        case moved(from: String)
        /// It was deleted, or came back (put back from the Trash): see `isGone`.
        case goneChanged
    }

    public private(set) var folder: String
    public private(set) var isGone: Bool
    private var stamp: FileStamp?

    public init(folder: String, in fileSystem: FileSystem) {
        self.folder = folder
        stamp = fileSystem.stamp(of: folder)
        isGone = stamp == nil
    }

    public mutating func check(in fileSystem: FileSystem) -> Change? {
        let wasGone = isGone
        if let known = stamp {
            switch DiskCheck.change(of: folder, known: known, in: fileSystem) {
            case .unchanged:
                isGone = false
            case .modified(let current):
                stamp = current
                isGone = false
            case .moved(let destination):
                let source = folder
                folder = destination
                stamp = fileSystem.stamp(of: destination)
                isGone = false
                return .moved(from: source)
            case .deleted:
                isGone = true
            }
        } else {
            // Missing when the window opened.
            stamp = fileSystem.stamp(of: folder)
            isGone = stamp == nil
        }
        return isGone == wasGone ? nil : .goneChanged
    }
}
