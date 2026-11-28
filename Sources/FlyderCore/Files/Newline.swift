import Foundation

/// Enter (F35): the new line keeps the current line's indentation. In Markdown, lists, tasks
/// and quotes continue ("- ", "2. ", "- [ ] ", "> "), and Enter on an empty item ends the list.
/// Only the current line is read.
public enum Newline {
    /// Indentation, then a list marker (with an optional task box) or a quote marker.
    private static let marker = try! NSRegularExpression(
        pattern: #"^([ \t]*)(?:([-*+]|(\d{1,9})([.)]))( \[[ xX]\])?[ \t]+|(>[ \t]?))"#
    )

    public static func edit(_ selection: NSRange, in text: NSString, markdown: Bool) -> TextEdit {
        let line = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let beforeCursor = NSRange(location: line.location, length: selection.location - line.location)
        let head = text.substring(with: beforeCursor)
        let indentation = String(head.prefix { $0 == " " || $0 == "\t" })
        var insert = "\n" + indentation

        if markdown, let match = marker.firstMatch(in: head, range: NSRange(location: 0, length: (head as NSString).length)) {
            let head = head as NSString
            let markerEnd = match.range.length
            let rest = text.substring(with: NSRange(location: selection.location + selection.length, length: lineEnd(line, in: text) - selection.location - selection.length))
            if markerEnd == head.length, rest.trimmingCharacters(in: .whitespaces).isEmpty, selection.length == 0 {
                // An empty item: Enter removes its marker and ends the list.
                let range = NSRange(location: line.location, length: lineEnd(line, in: text) - line.location)
                return TextEdit(range: range, text: "", selection: NSRange(location: line.location, length: 0))
            }
            insert += nextMarker(match, in: head)
        }
        let location = selection.location + (insert as NSString).length
        return TextEdit(range: selection, text: insert, selection: NSRange(location: location, length: 0))
    }

    /// The marker for the next item: the same bullet, the next number, an unchecked task box.
    private static func nextMarker(_ match: NSTextCheckingResult, in head: NSString) -> String {
        func group(_ index: Int) -> String? {
            let range = match.range(at: index)
            return range.location == NSNotFound ? nil : head.substring(with: range)
        }
        if let quote = group(6) { return quote }
        let bullet = group(3).flatMap(Int.init).map { "\($0 + 1)" + (group(4) ?? ".") } ?? group(2) ?? "-"
        return bullet + (group(5) != nil ? " [ ]" : "") + " "
    }

    /// The end of `line` without its line break.
    private static func lineEnd(_ line: NSRange, in text: NSString) -> Int {
        let end = NSMaxRange(line)
        return end > line.location && text.character(at: end - 1) == 10 ? end - 1 : end
    }
}
