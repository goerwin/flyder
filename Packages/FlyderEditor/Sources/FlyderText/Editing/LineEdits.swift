import Foundation

/// Line commands like VS Code's (F35): indent, outdent, delete, copy, select and insert lines.
/// They act on the current line, or every line a selection touches. Ranges are UTF-16.
public enum LineEdits {
    /// The whole lines `selection` touches, with their newlines. A selection ending at the
    /// very start of a line doesn't include that line.
    public static func lines(of selection: NSRange, in text: NSString) -> NSRange {
        var covered = selection
        if covered.length > 0, text.character(at: NSMaxRange(covered) - 1) == 0x0A { covered.length -= 1 }
        return text.lineRange(for: covered)
    }

    /// The file's indentation, like VS Code's "detect indentation": tabs if most indented lines
    /// start with a tab, else the most common step between the indents of neighboring lines.
    /// `defaultSize` is used when the file has no indented lines.
    /// Only the first `lineLimit` lines are read, so it's quick in any file.
    public static func indentation(in text: NSString, defaultSize: Int, lineLimit: Int = 10_000) -> Indentation {
        var (tabLines, spaceLines, lines, location) = (0, 0, 0, 0)
        var steps: [Int: Int] = [:]
        var previous = 0
        let (tab, space) = (UInt16(9), UInt16(32))
        while location < text.length, lines < lineLimit {
            let end = text.range(of: "\n", range: NSRange(location: location, length: text.length - location)).location
            let lineEnd = end == NSNotFound ? text.length : end
            var index = location
            while index < lineEnd, text.character(at: index) == space { index += 1 }
            let spaces = index - location
            let isBlank = index == lineEnd
            if location < lineEnd, text.character(at: location) == tab {
                tabLines += 1
            } else if !isBlank {
                if spaces > 0 { spaceLines += 1 }
                if spaces > previous, spaces - previous <= 8 { steps[spaces - previous, default: 0] += 1 }
                previous = spaces
            }
            lines += 1
            location = lineEnd + 1
        }
        if tabLines > spaceLines { return Indentation(usesTabs: true, size: defaultSize) }
        // Most common step; ties go to the smaller one.
        let size = steps.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key
        return Indentation(usesTabs: false, size: size ?? defaultSize)
    }

    /// Cmd+] or Tab over several lines: adds `unit` at the start of each non-empty line.
    public static func indent(_ selection: NSRange, in text: String, unit: String) -> TextEdit {
        reindent(selection, in: text) { line in
            line.trimmingCharacters(in: .whitespaces).isEmpty && selection.length > 0 ? line : unit + line
        }
    }

    /// Cmd+[ or Shift+Tab: removes one level (a tab, or up to `tabWidth` spaces) from each line.
    public static func outdent(_ selection: NSRange, in text: String, tabWidth: Int) -> TextEdit? {
        let edit = reindent(selection, in: text) { line in
            if line.hasPrefix("\t") { return String(line.dropFirst()) }
            return String(line.dropFirst(min(line.prefix { $0 == " " }.count, tabWidth)))
        }
        return edit.text == (text as NSString).substring(with: edit.range) ? nil : edit
    }

    /// Cmd+Shift+K: removes the lines, leaving the cursor at the start of the next one.
    public static func delete(_ selection: NSRange, in text: String) -> TextEdit {
        let string = text as NSString
        var block = lines(of: selection, in: string)
        // The last line has no newline: take the one before it instead.
        if NSMaxRange(block) == string.length, block.location > 0, !string.substring(with: block).hasSuffix("\n") {
            block = NSRange(location: block.location - 1, length: block.length + 1)
        }
        let cursor = min(block.location, string.length - block.length)
        return TextEdit(range: block, text: "", selection: NSRange(location: cursor, length: 0))
    }

    /// Option+Shift+Up/Down: copies the lines above or below; the copy gets the selection.
    public static func copy(_ selection: NSRange, in text: String, down: Bool) -> TextEdit {
        let string = text as NSString
        let block = lines(of: selection, in: string)
        var copied = string.substring(with: block)
        let hasNewline = copied.hasSuffix("\n")
        if !hasNewline { copied = down ? "\n" + copied : copied + "\n" }
        let at = down ? NSMaxRange(block) : block.location
        let shift = down ? (copied as NSString).length : 0
        return TextEdit(
            range: NSRange(location: at, length: 0), text: copied,
            selection: NSRange(location: selection.location + shift, length: selection.length)
        )
    }

    /// Cmd+C with nothing selected copies the caret's line, always ending in a newline.
    public static func copiedLine(at caret: Int, in text: String) -> String {
        let string = text as NSString
        let line = string.substring(with: string.lineRange(for: NSRange(location: caret, length: 0)))
        return line.hasSuffix("\n") ? line : line + "\n"
    }

    /// Cmd+V of a copied line with nothing selected: puts it above the caret's line, and the
    /// caret stays on the same text, like VS Code.
    public static func pasteLine(_ line: String, at caret: Int, in text: String) -> TextEdit {
        let start = (text as NSString).lineRange(for: NSRange(location: caret, length: 0)).location
        let length = (line as NSString).length
        return TextEdit(range: NSRange(location: start, length: 0), text: line, selection: NSRange(location: caret + length, length: 0))
    }

    /// Cmd+L: selects the whole lines; pressing it again adds the next line.
    public static func selectLine(_ selection: NSRange, in text: String) -> NSRange {
        let string = text as NSString
        let block = lines(of: selection, in: string)
        guard selection == block, NSMaxRange(block) < string.length else { return block }
        return NSUnionRange(block, string.lineRange(for: NSRange(location: NSMaxRange(block), length: 0)))
    }

    /// Cmd+Enter / Cmd+Shift+Enter: a new line below or above, with the current indentation.
    public static func insertLine(_ selection: NSRange, in text: String, below: Bool) -> TextEdit {
        let string = text as NSString
        let line = string.lineRange(for: NSRange(location: selection.location, length: 0))
        let lineText = string.substring(with: line)
        let indent = String(lineText.prefix { $0 == " " || $0 == "\t" })
        let indentLength = (indent as NSString).length
        if below {
            let end = lineText.hasSuffix("\n") ? NSMaxRange(line) - 1 : NSMaxRange(line)
            return TextEdit(
                range: NSRange(location: end, length: 0), text: "\n" + indent,
                selection: NSRange(location: end + 1 + indentLength, length: 0)
            )
        }
        return TextEdit(
            range: NSRange(location: line.location, length: 0), text: indent + "\n",
            selection: NSRange(location: line.location + indentLength, length: 0)
        )
    }

    /// Rewrites each touched line with `change`, keeping the selection on the same text.
    private static func reindent(_ selection: NSRange, in text: String, change: (String) -> String) -> TextEdit {
        let string = text as NSString
        let block = lines(of: selection, in: string)
        var result = ""
        // Each line's start (old offset), and how much it grew (negative: shrank).
        var deltas: [(start: Int, delta: Int)] = []
        var start = block.location
        for line in string.substring(with: block).split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let lineText = String(line.element)
            // `split` yields an empty piece after a final newline; it isn't a line of the block.
            if line.offset > 0, start >= NSMaxRange(block) { break }
            let changed = change(lineText)
            let delta = (changed as NSString).length - (lineText as NSString).length
            deltas.append((start, delta))
            result += changed + (start + (lineText as NSString).length < NSMaxRange(block) ? "\n" : "")
            start += (lineText as NSString).length + 1
        }
        /// Where `offset` ends up. Text before a line's indentation change keeps its place
        /// at the line start when `sticksToLineStart`; an outdent never moves past the line start.
        func map(_ offset: Int, sticksToLineStart: Bool) -> Int {
            var mapped = offset
            for (lineStart, delta) in deltas where lineStart <= offset {
                if lineStart == offset, sticksToLineStart { continue }
                mapped += delta < 0 ? -min(-delta, offset - lineStart) : delta
            }
            return mapped
        }
        let isEmpty = selection.length == 0
        let newStart = map(selection.location, sticksToLineStart: !isEmpty)
        let newEnd = isEmpty ? newStart : map(NSMaxRange(selection), sticksToLineStart: true)
        return TextEdit(range: block, text: result, selection: NSRange(location: newStart, length: newEnd - newStart))
    }
}

/// How a file is indented: one level is a tab, or `size` spaces.
public struct Indentation: Equatable, Sendable {
    public var usesTabs: Bool
    public var size: Int

    public init(usesTabs: Bool, size: Int) {
        self.usesTabs = usesTabs
        self.size = size
    }

    public var unit: String { usesTabs ? "\t" : String(repeating: " ", count: size) }
}
