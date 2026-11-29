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
