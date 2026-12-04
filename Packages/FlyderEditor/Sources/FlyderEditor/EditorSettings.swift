import AppKit
import FlyderText

/// Font, layout and caret settings, applied with `EditorEngine.apply(_:)`.
public struct EditorSettings: Equatable {
    /// Nil: the system's monospaced font.
    public var fontFamily: String?
    public var fontSize = 15.0
    public var wrap = true
    /// Spaces per indentation level (and a tab's width). Nil: 2 in Markdown, 4 elsewhere.
    /// Files already indented follow their own indentation.
    public var tabWidth: Int?
    public var lineNumbers = false
    /// Nil: the theme's accent.
    public var caretColor: NSColor?
    /// In points.
    public var caretWidth = 2.0
    /// Multiplies the editor's spacing: the space around the text, the gap after line
    /// numbers, and code block bands. For a host that zooms its whole UI; the font size
    /// and caret width are set on their own.
    public var scale = 1.0

    public init() {}

    func tabWidth(markdown: Bool) -> Int { tabWidth ?? (markdown ? 2 : 4) }
}
