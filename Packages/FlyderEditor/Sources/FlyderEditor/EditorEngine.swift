import AppKit
import FlyderText

/// A text editor, as the host app sees it. Kept thin so another engine (e.g. STTextView)
/// can be added by implementing only this protocol. `TextViewEngine` is the one in use.
@MainActor
public protocol EditorEngine: AnyObject {
    /// The editor to put on screen. The host may style its scrollers.
    var view: NSScrollView { get }
    var text: String { get set }
    /// UTF-16 length of `text`, without copying it.
    var textLength: Int { get }
    /// Starts a new undo step, so typing before and after this point undoes separately.
    func breakUndoCoalescing()
    /// Replaces the whole text as one edit (unlike setting `text`): undo brings the old text
    /// back, and `onTextChange` is called.
    func replaceAll(with text: String)
    /// Called after the user changes the text (not when `text` is set).
    var onTextChange: (() -> Void)? { get set }
    /// Cursor position (UTF-16 offset), saved in the session.
    var selection: Int { get set }
    var scrollY: Double { get set }
    /// The selected text, or "" when nothing is selected.
    var selectedText: String { get }
    /// Line, column and selection size, for the status bar (F24).
    var cursor: CursorPosition { get }
    /// Called when the cursor moves or the selection changes.
    var onSelectionChange: (() -> Void)? { get set }
    /// Colors Markdown or JSON (F19), or plain monospaced text.
    var highlighting: Highlighting { get set }
    /// Font, size, wrap, tab width and caret (F32).
    func apply(_ settings: EditorSettings)
    func focus()
    /// Selects `characters` on 1-based `line` (past the end: the last line), scrolls it into
    /// view and briefly highlights it. `characters` counts characters, like search matches.
    func reveal(line: Int, characters: Range<Int>)
}
