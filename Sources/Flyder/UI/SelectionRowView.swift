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

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        guard isSelected else { return }
        Colors.selection.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 1), xRadius: 6, yRadius: 6).fill()
    }
}
