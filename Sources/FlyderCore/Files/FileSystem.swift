import Foundation

/// File operations from the sidebar (F26), as a port so tests can use a fake.
public protocol FileSystem: Sendable {
    /// Creates an empty file. Fails if something already exists there.
    func createFile(at path: String) throws
    /// Renames or moves. Fails if the destination already exists.
    func move(_ path: String, to destination: String) throws
    /// Moves to the Trash, so it can be put back.
    func trash(_ path: String) throws
}

public struct LocalFileSystem: FileSystem {
    public init() {}

    public func createFile(at path: String) throws {
        try Data().write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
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
}

public enum PathMove {
    /// Where `path` ends up after `source` moved to `destination`: the new path if `path`
    /// is `source` or inside it (a renamed folder), otherwise nil.
    public static func moved(_ path: String, from source: String, to destination: String) -> String? {
        if path == source { return destination }
        return DisplayPath.relative(path, to: source).map { destination + "/" + $0 }
    }
}
