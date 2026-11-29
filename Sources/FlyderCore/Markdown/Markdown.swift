import Foundation

/// Markdown highlighting (F19), one line at a time so edits only restyle the lines they
/// touch. The only state carried between lines is the open code fence, if any.
/// Code blocks tagged with a language are colored by `CodeSyntax`.
/// Ranges are UTF-16, like AppKit text.
public enum Markdown {
    public enum Style: Equatable, Sendable {
        /// Markup characters: "#", "**", "`", ">", fences, link brackets and URLs.
        case syntax
        /// Inline code (code blocks are a `Block`, their text is colored by `CodeSyntax`).
        case code
        case heading, strong, emphasis, link, listMarker, quote
        case codeKeyword, codeString, codeNumber, codeComment
    }

    /// An open code fence.
    public struct Fence: Hashable, Sendable {
        /// "```" or "~~~~": a fence of the same kind and at least as long closes it.
        public var marker: String
        /// From the fence's info string ("```ts"). nil: the code isn't colored.
        public var language: CodeSyntax.Language?
        /// The previous line ended inside a block comment.
        public var inComment: Bool

        public init(_ marker: String, language: CodeSyntax.Language? = nil, inComment: Bool = false) {
            self.marker = marker
            self.language = language
            self.inComment = inComment
        }
    }

    /// What a whole line is part of, drawn behind its text.
    public enum Block: String, Sendable {
        /// A fenced code block: its opening fence, a line inside it, its closing fence.
        case codeStart, code, codeEnd
        case quote
    }

    public struct Span: Equatable, Sendable {
        public var range: NSRange
        public var style: Style

        public init(_ range: NSRange, _ style: Style) {
            self.range = range
            self.style = style
        }
    }

    public struct Line: Equatable, Sendable {
        /// Ranges are relative to the line.
        public var spans: [Span]
        /// The code fence still open after this line, or nil.
        public var fence: Fence?
        public var block: Block?

        public init(spans: [Span], fence: Fence?, block: Block? = nil) {
            self.spans = spans
            self.fence = fence
            self.block = block
        }
    }

    /// Styles one line (with or without its newline) that starts inside `fence`, if any.
    public static func line(_ text: String, fence: Fence?) -> Line {
        let line = text as NSString
        let content = NSRange(location: 0, length: text.hasSuffix("\n") ? line.length - 1 : line.length)
        func match(_ regex: NSRegularExpression) -> NSTextCheckingResult? {
            regex.firstMatch(in: text, range: content)
        }

        if var fence {
            if let close = match(Pattern.fenceClose), let marker = Range(close.range(at: 1), in: text),
               text[marker].first == fence.marker.first, text[marker].count >= fence.marker.count {
                return Line(spans: [Span(content, .syntax)], fence: nil, block: .codeEnd)
            }
            guard let language = fence.language else { return Line(spans: [], fence: fence, block: .code) }
            let code = line.substring(with: content)
            let spans = CodeSyntax.line(code, language: language, inComment: &fence.inComment).map { span in
                Span(span.range, codeStyles[span.token]!)
            }
            return Line(spans: spans, fence: fence, block: .code)
        }
        if let open = match(Pattern.fenceOpen), let marker = Range(open.range(at: 1), in: text) {
            let tag = Range(open.range(at: 2), in: text).map { String(text[$0]) } ?? ""
            let fence = Fence(String(text[marker]), language: CodeSyntax.Language(tag: tag))
            return Line(spans: [Span(content, .syntax)], fence: fence, block: .codeStart)
        }
        if match(Pattern.thematicBreak) != nil {
            return Line(spans: [Span(content, .syntax)], fence: nil)
        }

        var spans: [Span] = []
        var block: Block?
        if let heading = match(Pattern.heading) {
            spans.append(Span(content, .heading))
            spans.append(Span(heading.range(at: 1), .syntax))
        } else if let quote = match(Pattern.quote) {
            spans.append(Span(content, .quote))
            spans.append(Span(quote.range(at: 1), .syntax))
            block = .quote
        } else if let list = match(Pattern.listMarker) {
            spans.append(Span(list.range(at: 1), .listMarker))
        }
        spans += inline(text, in: content)
        return Line(spans: spans, fence: nil, block: block)
    }

    private static let codeStyles: [CodeSyntax.Token: Style] = [
        .keyword: .codeKeyword, .string: .codeString, .number: .codeNumber, .comment: .codeComment
    ]

    /// Code spans, bold, italics and links inside a line. Nothing inside code is styled.
    private static func inline(_ text: String, in content: NSRange) -> [Span] {
        var spans: [Span] = []
        var code: [NSRange] = []
        for found in Pattern.code.matches(in: text, range: content) {
            code.append(found.range)
            spans.append(Span(found.range, .code))
            spans.append(Span(found.range(at: 1), .syntax))
            spans.append(Span(found.range(at: 3), .syntax))
        }
        func outsideCode(_ range: NSRange) -> Bool { !code.contains { NSIntersectionRange($0, range).length > 0 } }
        for (pattern, style) in [(Pattern.strong, Style.strong), (Pattern.emphasisStar, .emphasis), (Pattern.emphasisUnderscore, .emphasis)] {
            for found in pattern.matches(in: text, range: content) where outsideCode(found.range) {
                spans.append(Span(found.range, style))
                spans.append(Span(found.range(at: 1), .syntax))
                spans.append(Span(found.range(at: 3), .syntax))
            }
        }
        for found in Pattern.link.matches(in: text, range: content) where outsideCode(found.range) {
            // The whole link is markup except its text.
            spans.append(Span(found.range, .syntax))
            spans.append(Span(found.range(at: 1), .link))
        }
        for found in Pattern.autolink.matches(in: text, range: content) where outsideCode(found.range) {
            spans.append(Span(found.range, .link))
        }
        return spans
    }

    /// Styles a text from the line at `start` (whose fence state is `fence`) to the end.
    /// Returns each line's range and styles, in order.
    public static func document(_ text: String, from start: Int = 0, fence: Fence? = nil) -> [(range: NSRange, line: Line)] {
        let string = text as NSString
        var result: [(NSRange, Line)] = []
        var fence = fence
        var location = start
        while location < string.length {
            let range = string.lineRange(for: NSRange(location: location, length: 0))
            let line = line(string.substring(with: range), fence: fence)
            result.append((range, line))
            fence = line.fence
            location = NSMaxRange(range)
        }
        return result
    }

    private enum Pattern {
        /// Group 2: the language tag of the info string, if any.
        static let fenceOpen = regex(#"^ {0,3}(`{3,}(?=[^`]*$)|~{3,})[ \t]*([\w+#.-]*)"#)
        static let fenceClose = regex(#"^ {0,3}(`{3,}|~{3,})[ \t]*$"#)
        static let thematicBreak = regex(#"^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$"#)
        static let heading = regex(#"^ {0,3}(#{1,6})(?=[ \t]|$)"#)
        static let quote = regex(#"^ {0,3}(>)"#)
        static let listMarker = regex(#"^[ \t]*([-*+]|\d{1,9}[.)])(?=[ \t]|$)"#)
        static let code = regex(#"(`+)(.+?)(\1)(?!`)"#)
        static let strong = regex(#"(\*\*|__)(?=\S)(.+?)(?<=\S)(\1)"#)
        static let emphasisStar = regex(#"(?<![*\\])(\*)(?=[^\s*])(.+?)(?<=[^\s*])(\*)(?!\*)"#)
        static let emphasisUnderscore = regex(#"(?<![\w_\\])(_)(?=[^\s_])(.+?)(?<=[^\s_])(_)(?![\w_])"#)
        static let link = regex(#"!?\[([^\]\n]+)\]\([^)\s]*(?:\s+"[^"]*")?\)"#)
        static let autolink = regex(#"<https?://[^>\s]+>"#)

        static func regex(_ pattern: String) -> NSRegularExpression {
            try! NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
        }
    }
}
