import Foundation

/// The lines of a new text in order, with the old text's removed lines among them: what the
/// History preview shows.
public struct LineDiff: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case kept, added, removed
    }

    public struct Line: Equatable, Sendable {
        public let kind: Kind
        public let text: Substring
    }

    public let lines: [Line]

    public init(from old: String, to new: String) {
        let (oldLines, newLines) = (Self.lines(old), Self.lines(new))
        let difference = newLines.difference(from: oldLines)
        let removed = Set(difference.removals.map(Self.offset))
        let inserted = Set(difference.insertions.map(Self.offset))
        var lines: [Line] = []
        var (i, j) = (0, 0)
        // A changed line shows its old text, then its new text.
        while i < oldLines.count || j < newLines.count {
            if i < oldLines.count, removed.contains(i) {
                lines.append(Line(kind: .removed, text: oldLines[i]))
                i += 1
            } else if j < newLines.count, inserted.contains(j) {
                lines.append(Line(kind: .added, text: newLines[j]))
                j += 1
            } else {
                lines.append(Line(kind: .kept, text: newLines[j]))
                i += 1
                j += 1
            }
        }
        self.lines = lines
    }

    private static func offset(of change: CollectionDifference<Substring>.Change) -> Int {
        switch change {
        case .insert(let offset, _, _), .remove(let offset, _, _): offset
        }
    }

    /// A text's lines, without their line breaks. A text ending in one ends in an empty line.
    static func lines(_ text: String) -> [Substring] {
        text.split(separator: "\n", omittingEmptySubsequences: false)
    }
}
