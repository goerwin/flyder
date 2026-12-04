import Foundation

/// What the editor colors a text as (F19).
public enum Highlighting: Equatable, Sendable {
    /// Plain monospaced text.
    case plain
    case markdown
    /// Keywords, strings, numbers and comments (and keys in JSON).
    case code(CodeSyntax.Language)

    /// What a file's name says to color it as (F19): its extension, except for shell
    /// startup files like `.zshrc`, which have none.
    public init(fileName: String) {
        let name = fileName.lowercased()
        if Self.shellFiles.contains(name) {
            self = .code(.shell)
            return
        }
        switch (name as NSString).pathExtension {
        case "md", "markdown", "mdown", "mkd": self = .markdown
        case "json", "jsonc", "json5": self = .code(.json)
        case "js", "jsx", "mjs", "cjs", "ts", "tsx", "mts", "cts": self = .code(.javascript)
        case "sh", "bash", "zsh": self = .code(.shell)
        default: self = .plain
        }
    }

    private static let shellFiles: Set = [
        ".zshrc", ".zprofile", ".zshenv", ".zlogin", ".zlogout", ".bashrc", ".bash_profile", ".profile"
    ]

    /// Highlighting costs ~0.7 s of background work and ~26 MB of memory per MB of text, so
    /// it's off above this many UTF-16 units (F22). Real notes never get near it.
    public static let sizeLimit = 5_000_000

    /// Styles one line (with or without its newline) that starts in `state`, the state the
    /// previous line ended in (nil for the first line).
    public func line(_ text: String, after state: Markdown.Fence?) -> Markdown.Line {
        switch self {
        case .plain: Markdown.Line(spans: [], fence: nil)
        case .markdown: Markdown.line(text, fence: state)
        case .code(let language): Self.codeLine(text, language: language, after: state)
        }
    }

    /// Styles a text from the line at `start`, which starts in `state`, to the end.
    /// Returns each line's range and styles, in order.
    public func document(_ text: String, from start: Int = 0, after state: Markdown.Fence? = nil) -> [(range: NSRange, line: Markdown.Line)] {
        let string = text as NSString
        var result: [(NSRange, Markdown.Line)] = []
        var state = state
        var location = start
        while location < string.length {
            let range = string.lineRange(for: NSRange(location: location, length: 0))
            let line = line(string.substring(with: range), after: state)
            result.append((range, line))
            state = line.fence
            location = NSMaxRange(range)
        }
        return result
    }

    /// A line of a code file. The file is like one code block that never closes, so its
    /// state between lines (an open block comment) is kept in a `Fence` with no marker,
    /// and it has no band behind it.
    private static func codeLine(_ text: String, language: CodeSyntax.Language, after state: Markdown.Fence?) -> Markdown.Line {
        var fence = state ?? Markdown.Fence("", language: language)
        let code = text.hasSuffix("\n") ? String(text.dropLast()) : text
        let spans = CodeSyntax.line(code, language: language, inComment: &fence.inComment).map { span in
            Markdown.Span(span.range, Markdown.codeStyles[span.token]!)
        }
        return Markdown.Line(spans: spans, fence: fence)
    }
}
