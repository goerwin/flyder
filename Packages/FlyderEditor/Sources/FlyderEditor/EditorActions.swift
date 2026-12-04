import AppKit
import FlyderText

/// The editor's own commands, for menu items and shortcuts. They reach the focused editor
/// through the responder chain: `#selector(EditorActions.moveLineUp(_:))`.
@MainActor
@objc public protocol EditorActions {
    func moveLineUp(_ sender: Any?)
    func moveLineDown(_ sender: Any?)
    func copyLineUp(_ sender: Any?)
    func copyLineDown(_ sender: Any?)
    func deleteLine(_ sender: Any?)
    func insertLineBelow(_ sender: Any?)
    func insertLineAbove(_ sender: Any?)
    func indentLines(_ sender: Any?)
    func outdentLines(_ sender: Any?)
    /// Back to where the cursor was, like Cursor's Cmd+U.
    func cursorUndo(_ sender: Any?)
    func cursorRedo(_ sender: Any?)
    /// Moves the caret to the selection's other end, so Shift+arrows extend it from there.
    func swapSelectionEnds(_ sender: Any?)
}
