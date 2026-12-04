import Foundation

/// Where the caret and selection were, for Cursor Undo and Cursor Redo (Cmd+U, Cmd+Shift+U),
/// like VS Code: they step back and forward through those places without touching the text.
public struct SelectionHistory: Sendable {
    /// Older places are dropped, like VS Code.
    public static let limit = 50
    private var back: [NSRange] = []
    private var forward: [NSRange] = []

    public init() {}

    /// The selection is leaving `selection` (moved by the user, not by an edit or by
    /// undo and redo here). Going somewhere new forgets the places ahead.
    public mutating func record(_ selection: NSRange) {
        guard back.last != selection else { return }
        back.append(selection)
        forward.removeAll()
        if back.count > Self.limit { back.removeFirst() }
    }

    /// The place before `current`, or nil at the oldest one.
    public mutating func undo(from current: NSRange) -> NSRange? {
        guard let previous = back.popLast() else { return nil }
        forward.append(current)
        return previous
    }

    /// The place `undo` left, or nil when there's none.
    public mutating func redo(from current: NSRange) -> NSRange? {
        guard let next = forward.popLast() else { return nil }
        back.append(current)
        return next
    }
}
