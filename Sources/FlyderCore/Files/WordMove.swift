import Foundation

/// Where Option+Left/Right (and Option+Delete) stop, like VS Code: at the start of the
/// previous word, or the end of the next one, where a run of punctuation ("](") also counts
/// as a word. macOS's own word moves skip punctuation. Offsets are UTF-16, for AppKit.
public enum WordMove {
    /// VS Code's default `editor.wordSeparators`.
    public static let separators = Set("`~!@#$%^&*()-=+[{]}\\|;:'\",.<>/?")

    private enum Kind {
        case space, newline, separator, word
    }

    public static func left(from offset: Int, in text: NSString) -> Int {
        var index = offset
        func previous() -> (location: Int, kind: Kind)? {
            guard index > 0 else { return nil }
            let range = text.rangeOfComposedCharacterSequence(at: index - 1)
            return (range.location, kind(of: text.substring(with: range)))
        }
        // At a line start, stop at the end of the line above.
        if let first = previous(), first.kind == .newline { return first.location }
        while let character = previous(), character.kind == .space { index = character.location }
        guard let run = previous()?.kind, run != .newline else { return index }
        while let character = previous(), character.kind == run { index = character.location }
        return index
    }

    public static func right(from offset: Int, in text: NSString) -> Int {
        var index = offset
        func next() -> (end: Int, kind: Kind)? {
            guard index < text.length else { return nil }
            let range = text.rangeOfComposedCharacterSequence(at: index)
            return (NSMaxRange(range), kind(of: text.substring(with: range)))
        }
        // At a line end, stop at the start of the line below.
        if let first = next(), first.kind == .newline { return first.end }
        while let character = next(), character.kind == .space { index = character.end }
        guard let run = next()?.kind, run != .newline else { return index }
        while let character = next(), character.kind == run { index = character.end }
        return index
    }

    private static func kind(of character: String) -> Kind {
        guard let first = character.first else { return .word }
        if first.isNewline { return .newline }
        if first.isWhitespace { return .space }
        return separators.contains(first) ? .separator : .word
    }
}
