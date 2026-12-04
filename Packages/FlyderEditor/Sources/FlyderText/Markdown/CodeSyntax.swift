import Foundation

/// Colors code in Markdown code blocks and JSON files (F19): keywords, strings, numbers,
/// comments and JSON keys.
/// One line at a time, like `Markdown`; the only state carried between lines is an open
/// block comment. It's a scanner, not a parser, so it's fast and never fails, and a few
/// rare cases (a string spanning lines) are colored as if they ended with the line.
public enum CodeSyntax {
    public enum Token: Equatable, Sendable {
        case keyword, string, number, comment
        /// A JSON object's key: a string followed by ":".
        case key
    }

    public enum Language: String, Equatable, Hashable, Sendable {
        /// JavaScript and TypeScript.
        case javascript
        /// JSON, with the comments JSONC and JSON5 allow.
        case json
        case shell
        case python
        /// Languages with `#` comments: Ruby, YAML, TOML...
        case hashComments
        /// Everything else: `//` and `/* */` comments and common keywords (Swift, Go, Rust, C, Java...).
        case generic

        /// The language of a code fence's info string ("ts", "bash"...). nil: no tag, no colors.
        public init?(tag: String) {
            let tag = tag.lowercased()
            guard !tag.isEmpty else { return nil }
            switch tag {
            case "js", "jsx", "mjs", "cjs", "javascript", "ts", "tsx", "typescript": self = .javascript
            case "json", "jsonc", "json5": self = .json
            case "sh", "bash", "zsh", "shell", "console", "fish", "ksh": self = .shell
            case "py", "python", "python3": self = .python
            case "rb", "ruby", "yaml", "yml", "toml", "perl", "pl", "r", "make", "makefile", "dockerfile", "conf", "nix", "elixir", "ex", "exs":
                self = .hashComments
            default: self = .generic
            }
        }

        fileprivate var keywords: Set<String> {
            switch self {
            case .javascript: Keywords.javascript
            case .json: Keywords.json
            case .shell: Keywords.shell
            case .python: Keywords.python
            case .hashComments, .generic: Keywords.generic
            }
        }

        fileprivate var lineComment: [UInt16] { self == .shell || self == .python || self == .hashComments ? Self.hash : Self.slashes }
        fileprivate var hasBlockComments: Bool { self == .javascript || self == .json || self == .generic }

        private static let hash = Array("#".utf16)
        private static let slashes = Array("//".utf16)
    }

    public struct Span: Equatable, Sendable {
        /// UTF-16, relative to the line.
        public var range: NSRange
        public var token: Token
    }

    /// The tokens of one line of code (without its newline). `inComment`: the line starts
    /// inside a block comment; on return, whether one is still open at its end.
    public static func line(_ text: String, language: Language, inComment: inout Bool) -> [Span] {
        let chars = Array(text.utf16)
        let end = chars.count
        var spans: [Span] = []
        var i = 0
        func add(_ start: Int, _ stop: Int, _ token: Token) {
            if stop > start { spans.append(Span(range: NSRange(location: start, length: stop - start), token: token)) }
        }
        func matches(_ pattern: [UInt16], at index: Int) -> Bool {
            index + pattern.count <= end && chars[index..<index + pattern.count].elementsEqual(pattern)
        }
        /// A JSON string ending at `index` is a key when a ":" follows it.
        func isKey(after index: Int) -> Bool {
            var j = index
            while j < end, isSpace(chars[j]) { j += 1 }
            return j < end && chars[j] == colon
        }
        /// Where the block comment starting its search at `index` ends, or nil if it doesn't on this line.
        func commentEnd(from index: Int) -> Int? {
            var j = index
            while j + 1 < end {
                if chars[j] == star, chars[j + 1] == slash { return j + 2 }
                j += 1
            }
            return nil
        }

        if inComment {
            guard let close = commentEnd(from: 0) else {
                add(0, end, .comment)
                return spans
            }
            add(0, close, .comment)
            inComment = false
            i = close
        }
        let lineComment = language.lineComment
        let keywords = language.keywords
        while i < end {
            let c = chars[i]
            let previous: UInt16? = i > 0 ? chars[i - 1] : nil
            // Shell: "#" only starts a comment at the start of a word ("$#" and "a#b" aren't).
            if matches(lineComment, at: i), language != .shell || previous.map(isSpace) ?? true {
                add(i, end, .comment)
                break
            }
            if language.hasBlockComments, c == slash, i + 1 < end, chars[i + 1] == star {
                guard let close = commentEnd(from: i + 2) else {
                    add(i, end, .comment)
                    inComment = true
                    break
                }
                add(i, close, .comment)
                i = close
                continue
            }
            if c == doubleQuote || c == singleQuote || c == backtick {
                var j = i + 1
                while j < end, chars[j] != c {
                    // Shell single quotes have no escapes.
                    j += chars[j] == backslash && !(language == .shell && c == singleQuote) ? 2 : 1
                }
                let stop = min(j + 1, end)
                add(i, stop, language == .json && isKey(after: stop) ? .key : .string)
                i = stop
                continue
            }
            if isDigit(c), !(previous.map(isWordCharacter) ?? false) {
                var j = i + 1
                while j < end, isWordCharacter(chars[j]) || chars[j] == dot && j + 1 < end && isDigit(chars[j + 1]) { j += 1 }
                add(i, j, .number)
                i = j
                continue
            }
            if isWordCharacter(c) {
                var j = i + 1
                while j < end, isWordCharacter(chars[j]) { j += 1 }
                // "$if" (shell, JS) and "-if" (a shell flag) aren't keywords.
                let isPrefixed = previous == dollar || language == .shell && previous == dash
                if !isPrefixed, j - i <= Keywords.longest, keywords.contains(String(decoding: chars[i..<j], as: UTF16.self)) {
                    add(i, j, .keyword)
                }
                i = j
                continue
            }
            i += 1
        }
        return spans
    }

    private static let (slash, star, dot, dash, dollar, backslash) = (UInt16(47), UInt16(42), UInt16(46), UInt16(45), UInt16(36), UInt16(92))
    private static let colon = UInt16(58)
    private static let (doubleQuote, singleQuote, backtick) = (UInt16(34), UInt16(39), UInt16(96))

    private static func isDigit(_ c: UInt16) -> Bool { c >= 48 && c <= 57 }
    private static func isSpace(_ c: UInt16) -> Bool { c == 32 || c == 9 }
    private static func isWordCharacter(_ c: UInt16) -> Bool {
        isDigit(c) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c > 127
    }

    private enum Keywords {
        public static let longest = 12
        public static let javascript: Set<String> = [
            "abstract", "any", "as", "async", "await", "boolean", "break", "case", "catch", "class", "const", "continue",
            "debugger", "declare", "default", "delete", "do", "else", "enum", "export", "extends", "false", "finally", "for",
            "from", "function", "get", "if", "implements", "import", "in", "instanceof", "interface", "keyof", "let", "namespace",
            "never", "new", "null", "number", "of", "private", "protected", "public", "readonly", "return", "satisfies", "set",
            "static", "string", "super", "switch", "this", "throw", "true", "try", "type", "typeof", "undefined", "unknown",
            "var", "void", "while", "with", "yield"
        ]
        public static let json: Set<String> = ["true", "false", "null"]
        public static let shell: Set<String> = [
            "alias", "case", "cd", "do", "done", "echo", "elif", "else", "esac", "eval", "exec", "exit", "export", "fi", "for",
            "function", "if", "in", "local", "printf", "read", "readonly", "return", "select", "set", "shift", "source", "then",
            "trap", "unset", "until", "while"
        ]
        public static let python: Set<String> = [
            "and", "as", "assert", "async", "await", "break", "case", "class", "continue", "def", "del", "elif", "else",
            "except", "False", "finally", "for", "from", "global", "if", "import", "in", "is", "lambda", "match", "None",
            "nonlocal", "not", "or", "pass", "raise", "return", "self", "True", "try", "while", "with", "yield"
        ]
        public static let generic: Set<String> = [
            "abstract", "and", "as", "async", "await", "begin", "bool", "break", "case", "catch", "char", "class", "const",
            "continue", "def", "default", "defer", "do", "double", "elif", "else", "elsif", "end", "enum", "export", "extends",
            "extension", "false", "False", "final", "finally", "float", "fn", "for", "func", "function", "fun", "go", "guard",
            "if", "impl", "implements", "import", "in", "include", "int", "interface", "is", "let", "long", "loop", "match",
            "mod", "module", "mut", "namespace", "new", "nil", "None", "not", "null", "or", "override", "package", "private",
            "protected", "protocol", "pub", "public", "require", "return", "self", "Self", "static", "string", "struct",
            "super", "switch", "then", "this", "throw", "throws", "trait", "true", "True", "try", "type", "typealias",
            "unless", "use", "using", "val", "var", "void", "when", "where", "while", "yield"
        ]
    }
}
