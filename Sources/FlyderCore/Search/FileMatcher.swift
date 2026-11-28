import Foundation

/// Fuzzy file matching for Cmd+P, as a port so the backend can be swapped (F30).
public protocol FileMatcher: Sendable {
    /// Best matches first. With an empty query: `pinned` first (e.g. open tabs), then the rest in order.
    func matches(for query: String, in paths: [String], pinned: [String], limit: Int) async throws -> [FileMatch]
}

extension FileFinder: FileMatcher {
    public func matches(for query: String, in paths: [String], pinned: [String], limit: Int) async throws -> [FileMatch] {
        search(query, in: paths, pinned: pinned, limit: limit)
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
        return output.split(separator: "\n").prefix(limit).map { line in
            let path = String(line)
            return FileMatch(path: path, highlights: finder.highlights(of: query, in: path))
        }
    }
}
