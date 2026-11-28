import Foundation

/// The last opened files and folders, newest first, without duplicates.
public struct RecentItems: Codable, Equatable, Sendable {
    public static let limit = 10
    public private(set) var paths: [String] = []

    public init(paths: [String] = []) {
        self.paths = Array(paths.prefix(Self.limit))
    }

    public mutating func add(_ path: String) {
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        if paths.count > Self.limit { paths.removeLast(paths.count - Self.limit) }
    }
}
