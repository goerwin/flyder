import Foundation

/// Option+Left/Right, Option+Delete, their word part (Ctrl+Option) versions and double-click
/// words, ported from VS Code's word operations (its macOS bindings). A word is a run of word characters or a run of VS Code's separators (so "](" is
/// one word); only spaces and tabs are whitespace. Moves stay on the caret's line, except at its
/// edges. Like VS Code, it reads UTF-16 units: an emoji's two halves are word characters, so
/// stops never split it.
public enum WordMove {
    /// VS Code's default `editor.wordSeparators`.
    public static let separators = Set("`~!@#$%^&*()-=+[{]}\\|;:'\",.<>/?".utf16)

    /// Option+Left: the start of the previous word, skipping a lone separator that follows a
    /// word ("foo.bar" goes to "foo"). From a line start, the start of the line above's last word.
    public static func left(from offset: Int, in text: NSString) -> Int { left(from: offset, in: text, to: .startPastLoneSeparator) }

    /// Option+Right: the end of the next word, skipping a lone separator before a word. From a
    /// line end, the end of the line below's first word.
    public static func right(from offset: Int, in text: NSString) -> Int { right(from: offset, in: text, to: .endPastLoneSeparator) }

    /// Ctrl+Option+Left: the nearest word start, word end or word part start (camelCase,
    /// snake_case, kebab-case).
    public static func partLeft(from offset: Int, in text: NSString) -> Int {
        max(left(from: offset, in: text, to: .start), left(from: offset, in: text, to: .end), partBoundaryLeft(from: offset, in: text))
    }

    /// Ctrl+Option+Right: the nearest word start, word end or word part boundary.
    public static func partRight(from offset: Int, in text: NSString) -> Int {
        min(right(from: offset, in: text, to: .start), right(from: offset, in: text, to: .endPastLoneSeparator), partBoundaryRight(from: offset, in: text))
    }

    /// What Option+Delete (backward) removes from a caret at `offset`: two or more spaces or tabs
    /// before it alone, else back to the previous word's start, else to the line start; at a line
    /// start, the line break. Nil at the start of the text.
    public static func deleteLeft(from offset: Int, in text: NSString) -> NSRange? { deleteLeft(from: offset, in: text, to: .start) }

    /// What Option+Fn+Delete (forward) removes: the spaces or tabs after the caret alone, else up
    /// to the next word's end, else to the line end; at a line end, the line break and the next
    /// line's indentation. Nil at the end of the text.
    public static func deleteRight(from offset: Int, in text: NSString) -> NSRange? { deleteRight(from: offset, in: text, to: .end) }

    /// Ctrl+Option+Delete: the shortest of the word deletes and back to the word part's start.
    public static func deletePartLeft(from offset: Int, in text: NSString) -> NSRange? {
        guard let start = deleteLeft(from: offset, in: text, to: .start), let end = deleteLeft(from: offset, in: text, to: .end) else { return nil }
        let part = partBoundaryLeft(from: offset, in: text)
        return [start, end, NSRange(location: part, length: offset - part)].max { $0.location < $1.location }
    }

    /// Ctrl+Option+Fn+Delete: the shortest of the forward word deletes and up to the next word part.
    public static func deletePartRight(from offset: Int, in text: NSString) -> NSRange? {
        guard let start = deleteRight(from: offset, in: text, to: .start), let end = deleteRight(from: offset, in: text, to: .end) else { return nil }
        let part = partBoundaryRight(from: offset, in: text)
        return [start, end, NSRange(location: offset, length: part - offset)].min { NSMaxRange($0) < NSMaxRange($1) }
    }

    /// Double-click: the word or run of separators at `offset` (a word also when the click is
    /// just past its end), else the whitespace between words.
    public static func word(at offset: Int, in text: NSString) -> NSRange {
        let line = Line(containing: offset, in: text)
        let index = line.index(of: offset)
        let previous = line.previousWord(before: index), next = line.nextWord(from: index)
        func touches(_ word: Word) -> Bool { word.start <= index && (word.kind == .word ? index <= word.end : index < word.end) }
        let (start, end) = if let previous, touches(previous) {
            (previous.start, previous.end)
        } else if let next, touches(next) {
            (next.start, next.end)
        } else {
            (previous?.end ?? 0, next?.start ?? line.count)
        }
        return NSRange(location: line.offset(of: start), length: end - start)
    }

    /// While dragging after a double-click: the word of word characters `offset` is inside (not
    /// at its edges), taken whole. Nil elsewhere, where the selection follows the mouse exactly.
    public static func word(inside offset: Int, in text: NSString) -> NSRange? {
        let line = Line(containing: offset, in: text)
        let index = line.index(of: offset)
        let inside = [line.previousWord(before: index), line.nextWord(from: index)].compactMap { $0 }
            .first { $0.kind == .word && $0.start < index && index < $0.end }
        return inside.map { NSRange(location: line.offset(of: $0.start), length: $0.end - $0.start) }
    }

    // MARK: VS Code's word navigation types

    private enum LeftStop { case start, startPastLoneSeparator, end }
    private enum RightStop { case start, endPastLoneSeparator }

    private static func left(from offset: Int, in text: NSString, to stop: LeftStop) -> Int {
        var line = Line(containing: offset, in: text)
        var index = line.index(of: offset)
        if index == 0, let above = line.above(in: text) {
            line = above
            index = line.count
        }
        var word = line.previousWord(before: index)
        switch stop {
        case .start:
            break
        case .startPastLoneSeparator:
            if let found = word, found.isLoneSeparator { word = line.previousWord(before: found.start) }
        case .end:
            if let found = word, index <= found.end { word = line.previousWord(before: found.start) }
            return line.offset(of: word?.end ?? 0)
        }
        return line.offset(of: word?.start ?? 0)
    }

    private static func right(from offset: Int, in text: NSString, to stop: RightStop) -> Int {
        var line = Line(containing: offset, in: text)
        var index = line.index(of: offset)
        var movedDown = false
        if index == line.count, let below = line.below(in: text) {
            line = below
            index = 0
            movedDown = true
        }
        var word = line.nextWord(from: index)
        switch stop {
        case .start:
            if let found = word, !movedDown, index >= found.start { word = line.nextWord(from: found.end) }
            return line.offset(of: word?.start ?? line.count)
        case .endPastLoneSeparator:
            if let found = word, found.isLoneSeparator { word = line.nextWord(from: found.end) }
            return line.offset(of: word?.end ?? line.count)
        }
    }

    private static func deleteLeft(from offset: Int, in text: NSString, to stop: LeftStop) -> NSRange? {
        guard offset > 0 else { return nil }
        let line = Line(containing: offset, in: text)
        let index = line.index(of: offset)
        var first = index
        while first > 0, line.kinds[first - 1] == .whitespace { first -= 1 }
        var word = line.previousWord(before: index)
        if stop == .end, let found = word, index <= found.end { word = line.previousWord(before: found.start) }
        let start: Int
        if index - first >= 2 {
            start = line.offset(of: first)
        } else if let word {
            start = line.offset(of: stop == .end ? word.end : word.start)
        } else if index > 0 {
            start = line.start
        } else {
            start = line.above(in: text)?.end ?? 0
        }
        return NSRange(location: start, length: offset - start)
    }

    private enum DeleteStop { case start, end }

    private static func deleteRight(from offset: Int, in text: NSString, to stop: DeleteStop) -> NSRange? {
        guard offset < text.length else { return nil }
        let line = Line(containing: offset, in: text)
        let index = line.index(of: offset)
        var last = index
        while last < line.count, line.kinds[last] == .whitespace { last += 1 }
        var word = line.nextWord(from: index)
        if stop == .start, let found = word, index >= found.start { word = line.nextWord(from: found.end) }
        let end: Int
        if last > index {
            end = line.offset(of: last)
        } else if let word {
            end = line.offset(of: stop == .start ? word.start : word.end)
        } else if index < line.count {
            end = line.end
        } else if let below = line.below(in: text) {
            end = below.offset(of: below.nextWord(from: 0)?.start ?? below.count)
        } else {
            return nil
        }
        return NSRange(location: offset, length: end - offset)
    }

    /// The nearest word part start before `offset` (ASCII only, like VS Code): after "_" or "-",
    /// before a capital that follows a lowercase letter or digit, or before the last capital of
    /// a run followed by lowercase ("HTTPResponse"). At a line start, the line above's end.
    private static func partBoundaryLeft(from offset: Int, in text: NSString) -> Int {
        let line = Line(containing: offset, in: text)
        let index = line.index(of: offset)
        guard index > 0 else { return line.above(in: text)?.end ?? offset }
        for right in stride(from: index - 1, to: 0, by: -1) where line.isPartBoundary(before: right, movingLeft: true) {
            return line.offset(of: right)
        }
        return line.start
    }

    private static func partBoundaryRight(from offset: Int, in text: NSString) -> Int {
        let line = Line(containing: offset, in: text)
        let index = line.index(of: offset)
        guard index < line.count else { return line.below(in: text)?.start ?? offset }
        for right in stride(from: index + 1, to: line.count, by: 1) where line.isPartBoundary(before: right, movingLeft: false) {
            return line.offset(of: right)
        }
        return line.end
    }

    private enum Kind {
        case whitespace, separator, word
    }

    private struct Word {
        /// UTF-16 indexes in the line.
        public let start: Int, end: Int
        public let kind: Kind
        /// The character just past the word, in the direction it was found (nil: the line's edge).
        public let beyond: Kind?

        public var isLoneSeparator: Bool { kind == .separator && end - start == 1 && beyond == .word }
    }

    /// One line's text (without its line break), as VS Code's search sees it.
    private struct Line {
        public let start: Int
        /// Where the text (before the line break) ends.
        public let end: Int
        /// Where the next line starts, after the line break.
        public let next: Int
        public let units: [unichar]
        /// Each unit's kind.
        public let kinds: [Kind]
        public var count: Int { kinds.count }

        public init(containing offset: Int, in text: NSString) {
            var start = 0, next = 0, end = 0
            text.getLineStart(&start, end: &next, contentsEnd: &end, for: NSRange(location: offset, length: 0))
            self.start = start
            self.end = end
            self.next = next
            units = (start..<end).map(text.character(at:))
            kinds = units.map(Line.kind(of:))
        }

        public func above(in text: NSString) -> Line? { start > 0 ? Line(containing: start - 1, in: text) : nil }
        public func below(in text: NSString) -> Line? { next > end ? Line(containing: next, in: text) : nil }

        public func offset(of index: Int) -> Int { start + index }
        public func index(of offset: Int) -> Int { min(max(offset - start, 0), count) }

        /// The word ending at or before `index`, scanning left past whitespace. Its end is the
        /// whole word's, even past `index`.
        public func previousWord(before index: Int) -> Word? {
            var kind: Kind?
            var i = index - 1
            while i >= 0 {
                let current = kinds[i]
                if let found = kind, current != found { return Word(start: i + 1, end: wordEnd(from: i + 1, kind: found), kind: found, beyond: current) }
                if current != .whitespace { kind = current }
                i -= 1
            }
            return kind.map { Word(start: 0, end: wordEnd(from: 0, kind: $0), kind: $0, beyond: nil) }
        }

        /// The word starting at or after `index`, scanning right past whitespace. Its start is the
        /// whole word's, even before `index`.
        public func nextWord(from index: Int) -> Word? {
            var kind: Kind?
            for i in index..<count {
                let current = kinds[i]
                if let found = kind, current != found { return Word(start: wordStart(from: i - 1, kind: found), end: i, kind: found, beyond: current) }
                if current != .whitespace { kind = current }
            }
            return kind.map { Word(start: wordStart(from: count - 1, kind: $0), end: count, kind: $0, beyond: nil) }
        }

        private func wordEnd(from index: Int, kind: Kind) -> Int {
            kinds[index...].firstIndex { $0 != kind } ?? count
        }

        private func wordStart(from index: Int, kind: Kind) -> Int {
            (kinds[...index].lastIndex { $0 != kind }).map { $0 + 1 } ?? 0
        }

        /// VS Code's word part boundaries, between the units at `right - 1` and `right`.
        public func isPartBoundary(before right: Int, movingLeft: Bool) -> Bool {
            func isLower(_ unit: unichar) -> Bool { (0x61...0x7A).contains(unit) }
            func isUpper(_ unit: unichar) -> Bool { (0x41...0x5A).contains(unit) }
            func isDigit(_ unit: unichar) -> Bool { (0x30...0x39).contains(unit) }
            let left = units[right - 1], current = units[right]
            for joiner: unichar in [0x5F, 0x2D] where movingLeft ? (left == joiner && current != joiner) : (left != joiner && current == joiner) {
                return true
            }
            if (isLower(left) || isDigit(left)) && isUpper(current) { return true }
            guard isUpper(left), isUpper(current), right + 1 < count else { return false }
            return isLower(units[right + 1]) || isDigit(units[right + 1])
        }

        private static func kind(of unit: unichar) -> Kind {
            if unit == 0x20 || unit == 0x09 { return .whitespace }
            return separators.contains(unit) ? .separator : .word
        }
    }
}
