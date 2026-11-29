import Foundation

/// Fuzzy file matching for Cmd+P, as a port so the backend can be swapped (F30).
public protocol FileMatcher: Sendable {
    /// `pinned` first (e.g. recently opened files; with a query, the ones that match), then the
    /// best matches (or, with an empty query, the rest in order).
    func matches(for query: String, in paths: [String], pinned: [String], limit: Int) async throws -> [FileMatch]

    /// The same matches, when they're quick enough to find while the user types (shown in
    /// the same frame as the typed letter). Nil means use `matches`.
    func immediateMatches(for query: String, in paths: [String], pinned: [String], limit: Int) -> [FileMatch]?
}

public extension FileMatcher {
    func immediateMatches(for query: String, in paths: [String], pinned: [String], limit: Int) -> [FileMatch]? { nil }
}

extension FileFinder: FileMatcher {
    /// Up to this many paths take a few milliseconds (50,000 fit in a frame, see F1).
    static let immediateLimit = 20_000

    public func matches(for query: String, in paths: [String], pinned: [String], limit: Int) async throws -> [FileMatch] {
        search(query, in: paths, pinned: pinned, limit: limit)
    }

    public func immediateMatches(for query: String, in paths: [String], pinned: [String], limit: Int) -> [FileMatch]? {
        paths.count <= Self.immediateLimit ? search(query, in: paths, pinned: pinned, limit: limit) : nil
    }
}

/// Matches with `fzf --filter` (F30). It costs a process start per query, so the
/// built-in matcher stays the default. Highlights come from the built-in matcher.
public struct FzfMatcher: FileMatcher {
    public let executable: URL
    private let finder = FileFinder()

    public init(executable: URL) {
        self.executable = executable
    }

    public func matches(for query: String, in paths: [String], pinned: [String], limit: Int) async throws -> [FileMatch] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return finder.search("", in: paths, pinned: pinned, limit: limit) }
        let input = Data(paths.joined(separator: "\n").utf8)
        let output = try await ProcessRunner.run(
            executable, arguments: ["--filter", query, "--scheme", "path"], in: NSTemporaryDirectory(), input: input
        )
        let found = output.split(separator: "\n").map(String.init)
        let matched = Set(found)
        let pinnedSet = Set(pinned)
        let ordered = pinned.filter(matched.contains) + found.filter { !pinnedSet.contains($0) }
        return ordered.prefix(limit).map { path in
            FileMatch(path: path, highlights: finder.highlights(of: query, in: path))
        }
    }
}
