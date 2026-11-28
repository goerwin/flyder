import AppKit

/// A list row whose selection is a soft rounded background only (like the active tab),
/// so selected rows never change size, weight or text color.
@MainActor
final class SelectionRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        Palette.selection.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 1), xRadius: 6, yRadius: 6).fill()
    }
}
