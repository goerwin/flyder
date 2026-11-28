import AppKit
import FlyderCore

/// The text editing component behind a tab. Kept thin so another engine
/// (e.g. STTextView) can be added by implementing only this protocol.
@MainActor
protocol EditorEngine: AnyObject {
    var view: NSView { get }
    var text: String { get set }
    /// UTF-16 length of `text`, without copying it.
    var textLength: Int { get }
    /// Starts a new undo step, so typing before and after this point undoes separately.
    func breakUndoCoalescing()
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
    /// Colors Markdown (F19). Off: plain monospaced text.
    var highlightsMarkdown: Bool { get set }
    /// Font, size, wrap and tab width from the config file (F32).
    func apply(_ config: EditorConfig)
    func focus()
    /// Selects `range` (UTF-16), scrolls it into view and briefly highlights it.
    func reveal(_ range: NSRange)
}
