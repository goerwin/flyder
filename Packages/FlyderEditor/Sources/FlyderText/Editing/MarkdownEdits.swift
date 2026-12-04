import Foundation

/// The Markdown buttons of the iPhone keyboard bar. The line ones change every line a
/// selection touches (but empty ones), and return nil when nothing changes.
public enum MarkdownEdits {
    /// A backtick, or backticks around the selection (the caret goes after them).
    public static func code(_ selection: NSRange, in text: String) -> TextEdit {
        let selected = (text as NSString).substring(with: selection)
        let inserted = selected.isEmpty ? "`" : "`" + selected + "`"
        return TextEdit(range: selection, text: inserted, selection: NSRange(location: selection.location + (inserted as NSString).length, length: 0))
    }

    /// "[]()" with the caret in the brackets, or "[selection]()" with the caret in the parentheses.
    public static func link(_ selection: NSRange, in text: String) -> TextEdit {
        let selected = (text as NSString).substring(with: selection)
        let caret = selection.location + (selected.isEmpty ? 1 : selection.length + 3)
        return TextEdit(range: selection, text: "[" + selected + "]()", selection: NSRange(location: caret, length: 0))
    }

    /// "# " → "## " → ... → "###### " → no heading. Plain text becomes "# ".
    public static func heading(_ selection: NSRange, in text: String) -> TextEdit? {
        change(selection, in: text) { line in
            let hashes = line.prefix { $0 == "#" }.count
            guard hashes > 0, line.dropFirst(hashes).hasPrefix(" ") else { return "# " + line }
            return hashes < 6 ? "#" + line : String(line.dropFirst(hashes + 1))
        }
    }

    /// Adds "- " after the indentation, or removes it.
    public static func list(_ selection: NSRange, in text: String) -> TextEdit? {
        change(selection, in: text) { line in
            let (indent, rest) = split(line)
            return indent + (rest.hasPrefix("- ") ? String(rest.dropFirst(2)) : "- " + rest)
        }
    }

    /// No box → "- [ ] " → "- [x] " → a plain list item.
    public static func checkbox(_ selection: NSRange, in text: String) -> TextEdit? {
        change(selection, in: text) { line in
            let (indent, rest) = split(line)
            if rest.hasPrefix("- [ ] ") { return indent + "- [x] " + rest.dropFirst(6) }
            if rest.lowercased().hasPrefix("- [x] ") { return indent + "- " + rest.dropFirst(6) }
            return indent + "- [ ] " + (rest.hasPrefix("- ") ? String(rest.dropFirst(2)) : rest)
        }
    }

    private static func split(_ line: String) -> (indent: String, rest: String) {
        let indent = line.prefix { $0 == " " || $0 == "\t" }
        return (String(indent), String(line.dropFirst(indent.count)))
    }

    private static func change(_ selection: NSRange, in text: String, _ change: (String) -> String) -> TextEdit? {
        let edit = LineEdits.reindent(selection, in: text) { line in
            selection.length > 0 && line.trimmingCharacters(in: .whitespaces).isEmpty ? line : change(line)
        }
        return edit.text == (text as NSString).substring(with: edit.range) ? nil : edit
    }
}
