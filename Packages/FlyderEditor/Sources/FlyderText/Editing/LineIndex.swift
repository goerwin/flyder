import Foundation

/// Where each line starts (UTF-16 offsets), to find line numbers fast (F24).
/// Kept up to date with `update` after each edit, which only rescans the edited part.
public struct LineIndex: Sendable {
    /// The first line starts at 0.
    private(set) var starts: [Int]

    public init(_ text: String) {
        self.init(text as NSString)
    }

    public init(_ text: NSString) {
        starts = [0] + Self.lineStarts(in: text, range: NSRange(location: 0, length: text.length))
    }

    public var lineCount: Int { starts.count }

    /// Applies an edit, as `NSTextStorage` reports it: `editedRange` is in the new text.
    public mutating func update(editedRange: NSRange, changeInLength delta: Int, in text: NSString) {
        let location = editedRange.location
        let oldEnd = NSMaxRange(editedRange) - delta
        // Starts inside the old edited text came from its newlines; later ones move by `delta`.
        let first = firstIndex(after: location)
        let next = firstIndex(after: oldEnd)
        let moved = starts[next...].map { $0 + delta }
        starts.replaceSubrange(first..., with: Self.lineStarts(in: text, range: editedRange) + moved)
    }

    /// 1-based line containing the UTF-16 `offset`.
    public func line(at offset: Int) -> Int {
        firstIndex(after: offset)
    }

    /// 1-based column of `offset` in UTF-16 units, like VS Code ("😀" counts 2). Instant,
    /// unlike counting characters, which would read the line on every cursor move.
    public func column(at offset: Int) -> Int {
        offset - starts[line(at: offset) - 1] + 1
    }

    /// The range (UTF-16) of `characters` on 1-based `line` of `text`, the text this index
    /// describes. `characters` counts characters, like search matches ("ñ" or an emoji is one),
    /// and is clamped to the line. A line past the end is the last line; below 1, nil.
    public func range(line: Int, characters: Range<Int>, in text: NSString) -> NSRange? {
        guard line >= 1 else { return nil }
        let index = min(line, starts.count) - 1
        let start = starts[index]
        let end = index + 1 < starts.count ? starts[index + 1] - 1 : text.length
        // Only this line is read.
        let lineText = text.substring(with: NSRange(location: start, length: end - start))
        let from = lineText.index(lineText.startIndex, offsetBy: characters.lowerBound, limitedBy: lineText.endIndex) ?? lineText.endIndex
        let to = lineText.index(from, offsetBy: characters.count, limitedBy: lineText.endIndex) ?? lineText.endIndex
        let range = NSRange(from..<to, in: lineText)
        return NSRange(location: start + range.location, length: range.length)
    }

    /// The index of the first start greater than `offset`.
    private func firstIndex(after offset: Int) -> Int {
        var low = 0, high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= offset { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// Offsets just after each newline in `range`, read in chunks (much faster than per character).
    private static func lineStarts(in text: NSString, range: NSRange) -> [Int] {
        var starts: [Int] = []
        var buffer = [unichar](repeating: 0, count: 4096)
        var location = range.location
        while location < NSMaxRange(range) {
            let length = min(buffer.count, NSMaxRange(range) - location)
            text.getCharacters(&buffer, range: NSRange(location: location, length: length))
            for index in 0..<length where buffer[index] == 0x0A { starts.append(location + index + 1) }
            location += length
        }
        return starts
    }
}

/// The cursor as the status bar shows it (F24), like VS Code: "Ln 12, Col 5 (3 selected)".
public struct CursorPosition: Equatable, Sendable, CustomStringConvertible {
    public var line: Int
    public var column: Int
    /// Selected UTF-16 units, like VS Code.
    public var selected: Int

    public init(line: Int, column: Int, selected: Int = 0) {
        self.line = line
        self.column = column
        self.selected = selected
    }

    public var description: String {
        "Ln \(line), Col \(column)" + (selected > 0 ? " (\(selected) selected)" : "")
    }
}
