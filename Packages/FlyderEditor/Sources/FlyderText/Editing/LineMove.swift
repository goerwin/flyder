import Foundation

/// A change to apply to the editor's text, as one undo step. Ranges are UTF-16.
public struct TextEdit: Equatable, Sendable {
    /// Replace this range with `text`...
    public var range: NSRange
    public var text: String
    /// ...then select this.
    public var selection: NSRange

    public init(range: NSRange, text: String, selection: NSRange) {
        self.range = range
        self.text = text
        self.selection = selection
    }
}

/// Moving the current line, or the lines a selection touches, up or down (F20).
/// Ranges are UTF-16, like AppKit text views.
public enum LineMove {
    public enum Direction: Sendable { case up, down }

    /// Nil when the lines are already at the top or bottom.
    public static func edit(moving direction: Direction, selection: NSRange, in text: String) -> TextEdit? {
        let string = text as NSString
        let block = LineEdits.lines(of: selection, in: string)
        let blockText = string.substring(with: block)
        let blockHasNewline = blockText.hasSuffix("\n")

        switch direction {
        case .up:
            guard block.location > 0 else { return nil }
            let previous = string.lineRange(for: NSRange(location: block.location - 1, length: 0))
            let previousText = string.substring(with: previous)
            // The last line has no newline: it borrows the previous line's.
            let moved = blockHasNewline ? blockText + previousText : blockText + "\n" + String(previousText.dropLast())
            return TextEdit(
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
            // Below a last line without a newline, the block loses its own: a selection that
            // took it ends at the text's end instead.
            let start = selection.location + shift
            let end = min(start + selection.length, block.location + (moved as NSString).length)
            return TextEdit(
                range: NSRange(location: block.location, length: block.length + next.length),
                text: moved,
                selection: NSRange(location: start, length: end - start)
            )
        }
    }
}
