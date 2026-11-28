import Foundation

/// Moving the current line, or the lines a selection touches, up or down (F20).
/// Ranges are UTF-16, like AppKit text views.
public enum LineMove {
    public enum Direction: Sendable { case up, down }

    public struct Edit: Equatable, Sendable {
        /// Replace this range with `text`...
        public var range: NSRange
        public var text: String
        /// ...then select this, so the moved text stays selected.
        public var selection: NSRange
    }

    /// Nil when the lines are already at the top or bottom.
    public static func edit(moving direction: Direction, selection: NSRange, in text: String) -> Edit? {
        let string = text as NSString
        // A selection ending at the very start of a line doesn't include that line.
        var covered = selection
        if covered.length > 0, string.character(at: NSMaxRange(covered) - 1) == 0x0A { covered.length -= 1 }
        let block = string.lineRange(for: covered)
        let blockText = string.substring(with: block)
        let blockHasNewline = blockText.hasSuffix("\n")

        switch direction {
        case .up:
            guard block.location > 0 else { return nil }
            let previous = string.lineRange(for: NSRange(location: block.location - 1, length: 0))
            let previousText = string.substring(with: previous)
            // The last line has no newline: it borrows the previous line's.
            let moved = blockHasNewline ? blockText + previousText : blockText + "\n" + String(previousText.dropLast())
            return Edit(
                range: NSRange(location: previous.location, length: previous.length + block.length),
                text: moved,
                selection: NSRange(location: selection.location - previous.length, length: selection.length)
            )
        case .down:
            // Lines ending without a newline are the last line: nothing below.
            guard blockHasNewline else { return nil }
            let next = string.lineRange(for: NSRange(location: NSMaxRange(block), length: 0))
            let nextText = string.substring(with: next)
            let nextHasNewline = nextText.hasSuffix("\n")
            let moved = nextHasNewline ? nextText + blockText : nextText + "\n" + String(blockText.dropLast())
            let shift = (nextText as NSString).length + (nextHasNewline ? 0 : 1)
            return Edit(
                range: NSRange(location: block.location, length: block.length + next.length),
                text: moved,
                selection: NSRange(location: selection.location + shift, length: selection.length)
            )
        }
    }
}
