import Foundation

/// Option+Left/Right and Option+Delete, ported from VS Code's word operations (its macOS
/// bindings). A word is a run of word characters or a run of VS Code's separators (so "](" is
/// one word); only spaces and tabs are whitespace. Moves stay on the caret's line, except at its
/// edges. Like VS Code, it reads UTF-16 units: an emoji's two halves are word characters, so
/// stops never split it.
enum WordMove {
    /// VS Code's default `editor.wordSeparators`.
    static let separators = Set("`~!@#$%^&*()-=+[{]}\\|;:'\",.<>/?".utf16)

    /// Option+Left: the start of the previous word, skipping a lone separator that follows a
    /// word ("foo.bar" goes to "foo"). From a line start, the start of the line above's last word.
    static func left(from offset: Int, in text: NSString) -> Int {
        var line = Line(containing: offset, in: text)
        var index = line.index(of: offset)
        if index == 0, let above = line.above(in: text) {
            line = above
            index = line.count
        }
        var word = line.previousWord(before: index)
        if let found = word, found.isLoneSeparator { word = line.previousWord(before: found.start) }
        return line.offset(of: word?.start ?? 0)
    }

    /// Option+Right: the end of the next word, skipping a lone separator before a word. From a
    /// line end, the end of the line below's first word.
    static func right(from offset: Int, in text: NSString) -> Int {
        var line = Line(containing: offset, in: text)
        var index = line.index(of: offset)
        if index == line.count, let below = line.below(in: text) {
            line = below
            index = 0
        }
        var word = line.nextWord(from: index)
        if let found = word, found.isLoneSeparator { word = line.nextWord(from: found.end) }
        return line.offset(of: word?.end ?? line.count)
    }

    /// What Option+Delete (backward) removes from a caret at `offset`: two or more spaces or tabs
    /// before it alone, else back to the previous word's start, else to the line start; at a line
    /// start, the line break. Nil at the start of the text.
    static func deleteLeft(from offset: Int, in text: NSString) -> NSRange? {
        guard offset > 0 else { return nil }
        let line = Line(containing: offset, in: text)
        let index = line.index(of: offset)
        var first = index
        while first > 0, line.kinds[first - 1] == .whitespace { first -= 1 }
        let start: Int
        if index - first >= 2 {
            start = line.offset(of: first)
        } else if let word = line.previousWord(before: index) {
            start = line.offset(of: word.start)
        } else if index > 0 {
            start = line.start
        } else {
            start = line.above(in: text)?.end ?? 0
        }
        return NSRange(location: start, length: offset - start)
    }

    /// What Option+Fn+Delete (forward) removes: the spaces or tabs after the caret alone, else up
    /// to the next word's end, else to the line end; at a line end, the line break and the next
    /// line's indentation. Nil at the end of the text.
    static func deleteRight(from offset: Int, in text: NSString) -> NSRange? {
        guard offset < text.length else { return nil }
        let line = Line(containing: offset, in: text)
        let index = line.index(of: offset)
        var last = index
        while last < line.count, line.kinds[last] == .whitespace { last += 1 }
        let end: Int
        if last > index {
            end = line.offset(of: last)
        } else if let word = line.nextWord(from: index) {
            end = line.offset(of: word.end)
        } else if index < line.count {
            end = line.end
        } else if let below = line.below(in: text) {
            end = below.offset(of: below.nextWord(from: 0)?.start ?? below.count)
        } else {
            return nil
        }
        return NSRange(location: offset, length: end - offset)
    }

    private enum Kind {
        case whitespace, separator, word
    }

    private struct Word {
        /// UTF-16 indexes in the line.
        let start: Int, end: Int
        let kind: Kind
        /// The character just past the word, in the direction it was found (nil: the line's edge).
        let beyond: Kind?

        var isLoneSeparator: Bool { kind == .separator && end - start == 1 && beyond == .word }
    }

    /// One line's text (without its line break), as VS Code's search sees it.
    private struct Line {
        let start: Int
        /// Where the text (before the line break) ends.
        let end: Int
        /// Where the next line starts, after the line break.
        let next: Int
        /// Each UTF-16 unit's kind.
        let kinds: [Kind]
        var count: Int { kinds.count }

        init(containing offset: Int, in text: NSString) {
            var start = 0, next = 0, end = 0
            text.getLineStart(&start, end: &next, contentsEnd: &end, for: NSRange(location: offset, length: 0))
            self.start = start
            self.end = end
            self.next = next
            kinds = (start..<end).map { Line.kind(of: text.character(at: $0)) }
        }

        func above(in text: NSString) -> Line? { start > 0 ? Line(containing: start - 1, in: text) : nil }
        func below(in text: NSString) -> Line? { next > end ? Line(containing: next, in: text) : nil }

        func offset(of index: Int) -> Int { start + index }
        func index(of offset: Int) -> Int { min(max(offset - start, 0), count) }

        /// The word ending at or before `index`, scanning left past whitespace. Its end is the
        /// whole word's, even past `index`.
        func previousWord(before index: Int) -> Word? {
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
        func nextWord(from index: Int) -> Word? {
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

        private static func kind(of unit: unichar) -> Kind {
            if unit == 0x20 || unit == 0x09 { return .whitespace }
            return separators.contains(unit) ? .separator : .word
        }
    }
}
