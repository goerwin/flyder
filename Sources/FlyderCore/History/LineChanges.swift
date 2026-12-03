import Foundation

/// How many lines going from one text to another adds and removes.
public struct LineChanges: Equatable, Sendable {
    public let added: Int
    public let removed: Int

    public init(from old: String, to new: String) {
        let lines = { (text: String) in text.split(separator: "\n", omittingEmptySubsequences: false) }
        let difference = lines(new).difference(from: lines(old))
        added = difference.insertions.count
        removed = difference.removals.count
    }
}
