import AppKit

/// A list row whose selection is a soft rounded background only (like the active tab),
/// so selected rows never change size, weight or text color. Lists using it turn off
/// AppKit's own highlight (`selectionHighlightStyle = .none`): a source list draws its own
/// blue one, with white text, instead of calling `drawSelection`.
@MainActor
final class SelectionRowView: NSTableRowView {
    override var isSelected: Bool {
        didSet { if isSelected != oldValue { needsDisplay = true } }
    }

    /// Selection in gray while the list doesn't have the keyboard, like VS Code, so the
    /// selected row and where typing goes are told apart.
    var dimsWhenInactive = false

    /// AppKit sets it while the list is first responder in the key window.
    override var isEmphasized: Bool {
        didSet { if isEmphasized != oldValue, dimsWhenInactive { needsDisplay = true } }
    }

    /// Set by lists that track the mouse. Selection wins over it.
    var isHovered = false {
        didSet { if isHovered != oldValue { needsDisplay = true } }
    }

    /// Space at the row's top that its background leaves out.
    var topSpace: CGFloat = 0

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if isSelected {
            (dimsWhenInactive && !isEmphasized ? Colors.inactiveSelection : Colors.selection).setFill()
        } else if isHovered {
            Colors.subtleHover.setFill()
        } else {
            return
        }
        var area = bounds.insetBy(dx: Zoom.size(8), dy: 1)
        // Row views are flipped: the top is at 0.
        area.origin.y += topSpace
        area.size.height -= topSpace
        NSBezierPath(roundedRect: area, xRadius: Zoom.size(6), yRadius: Zoom.size(6)).fill()
    }
}
