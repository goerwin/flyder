import Foundation

/// Decides which window an opened file or folder goes to.
public enum WindowRouter {
    public struct Candidate: Equatable, Sendable {
        public let id: UUID
        public let folder: String?

        public init(id: UUID, folder: String?) {
            self.id = id
            self.folder = folder
        }
    }

    /// The window whose folder contains `path` (the deepest one wins), else the
    /// last active window. nil means a new window.
    public static func window(forFile path: String, in windows: [Candidate], lastActive: UUID?) -> UUID? {
        let containing = windows
            .filter { $0.folder.map { DisplayPath.relative(path, to: $0) != nil } ?? false }
            .max { ($0.folder?.count ?? 0) < ($1.folder?.count ?? 0) }
        return containing?.id ?? lastActive.flatMap { id in windows.contains { $0.id == id } ? id : nil } ?? windows.last?.id
    }

    /// The window showing exactly this folder. nil means a new window.
    public static func window(forFolder folder: String, in windows: [Candidate]) -> UUID? {
        windows.first { $0.folder == folder }?.id
    }
}
