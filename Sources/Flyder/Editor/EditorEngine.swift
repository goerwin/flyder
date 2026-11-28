import AppKit

/// The text editing component behind a tab. Kept thin so another engine
/// (e.g. STTextView) can be added by implementing only this protocol.
@MainActor
protocol EditorEngine: AnyObject {
    var view: NSView { get }
    var text: String { get set }
    /// Called after the user changes the text (not when `text` is set).
    var onTextChange: (() -> Void)? { get set }
    /// Cursor position (UTF-16 offset), saved in the session.
    var selection: Int { get set }
    var scrollY: Double { get set }
    func focus()
}
