import Foundation

/// How many lines going from one text to another adds and removes.
public struct LineChanges: Equatable, Sendable {
    public let added: Int
    public let removed: Int

    public init(from old: String, to new: String) {
        let difference = LineDiff.lines(new).difference(from: LineDiff.lines(old))
        added = difference.insertions.count
        removed = difference.removals.count
    }
}
