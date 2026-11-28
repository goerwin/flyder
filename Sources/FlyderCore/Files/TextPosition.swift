import Foundation

public enum TextPosition {
    /// Number of lines; an empty text has one (empty) line.
    public static func lineCount(in text: String) -> Int {
        text.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
    }

    /// The range of `characters` on 1-based `line` of `text`, in UTF-16 units for AppKit
    /// text views. Nil if the line doesn't exist. Characters past the line's end are clamped.
    public static func range(line: Int, characters: Range<Int>, in text: String) -> NSRange? {
        guard line >= 1 else { return nil }
        var lineStart = text.startIndex
        for _ in 1..<line {
            guard let newline = text[lineStart...].firstIndex(of: "\n") else { return nil }
            lineStart = text.index(after: newline)
        }
        let lineEnd = text[lineStart...].firstIndex(of: "\n") ?? text.endIndex
        let lineText = text[lineStart..<lineEnd]
        let start = lineText.index(lineStart, offsetBy: characters.lowerBound, limitedBy: lineEnd) ?? lineEnd
        let end = lineText.index(start, offsetBy: characters.count, limitedBy: lineEnd) ?? lineEnd
        return NSRange(start..<end, in: text)
    }
}

/// Where each line starts (UTF-16 offsets), to find line numbers fast (F24).
/// Kept up to date with `update` after each edit, which only rescans the edited part.
public struct LineIndex: Sendable {
    /// The first line starts at 0.
    public private(set) var starts: [Int]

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

    /// 1-based column of `offset` in characters, as people count them ("é" or "😀" is one).
    /// Only the text before `offset` on its line is read.
    public func column(at offset: Int, in text: NSString) -> Int {
        let start = starts[line(at: offset) - 1]
        return text.substring(with: NSRange(location: start, length: min(offset, text.length) - start)).count + 1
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
    /// Selected characters, as people count them.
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
