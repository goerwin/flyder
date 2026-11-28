import Foundation
import FuzzyMatch

public struct FileMatch: Equatable, Sendable {
    /// Path relative to the folder (or absolute for loose files).
    public let path: String
    /// Matched character offsets in `path`, for highlighting.
    public let highlights: [Range<Int>]

    public init(path: String, highlights: [Range<Int>] = []) {
        self.path = path
        self.highlights = highlights
    }
}

/// Fuzzy file search for Cmd+P (F27), fzf-style (Smith-Waterman), via FuzzyMatch.
public struct FileFinder: Sendable {
    private let matcher = FuzzyMatcher(config: .smithWaterman)

    public init() {}

    /// - Parameter pinned: paths shown first when the query is empty (e.g. open tabs).
    public func search(_ query: String, in paths: [String], pinned: [String] = [], limit: Int = 50) -> [FileMatch] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else {
            let pinnedSet = Set(pinned)
            let rest = paths.lazy.filter { !pinnedSet.contains($0) }
            return (pinned + rest.prefix(limit)).prefix(limit).map { FileMatch(path: $0) }
        }
        let prepared = matcher.prepare(query)
        // Rank a bit wider than shown, then prefer matches in the file name and shorter paths.
        let candidates = matcher.topMatches(paths, against: prepared, limit: limit * 2)
        var ranked: [(path: String, score: Double)] = candidates.map { result in
            let name = (result.candidate as NSString).lastPathComponent
            let nameBonus: Double = matcher.score(name, against: query) != nil ? 0.1 : 0
            return (result.candidate, result.match.score + nameBonus)
        }
        ranked.sort { $0.score != $1.score ? $0.score > $1.score : $0.path.count < $1.path.count }
        return ranked.prefix(limit).map { entry in
            FileMatch(path: entry.path, highlights: offsets(of: matcher.highlight(entry.path, against: prepared) ?? [], in: entry.path))
        }
    }

    /// Where `query` matches in `path`, as character offsets.
    public func highlights(of query: String, in path: String) -> [Range<Int>] {
        offsets(of: matcher.highlight(path, against: matcher.prepare(query)) ?? [], in: path)
    }

    private func offsets(of ranges: [Range<String.Index>], in path: String) -> [Range<Int>] {
        ranges.map { range in
            let lower = path.distance(from: path.startIndex, to: range.lowerBound)
            return lower..<(lower + path.distance(from: range.lowerBound, to: range.upperBound))
        }
    }
}
