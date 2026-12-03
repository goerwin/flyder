import AppKit

/// Gives the list row under the mouse a faint background (`SelectionRowView.isHovered`), like
/// VS Code. It's worked out from where the mouse is, so it stays right while the list scrolls
/// or changes under a still mouse. Lists call `update()` from their delegate's row view
/// `didAdd` and `didRemove` methods, and keep this object alive (the tracking area doesn't).
@MainActor
final class RowHover: NSResponder {
    private weak var table: NSTableView?
    private var isMouseInside = false

    /// Call once the table is its scroll view's document view.
    func attach(to table: NSTableView) {
        self.table = table
        table.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self))
        guard let clip = table.enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(update), name: NSView.boundsDidChangeNotification, object: clip)
    }

    override func mouseEntered(with event: NSEvent) {
        isMouseInside = true
        update()
    }

    override func mouseMoved(with event: NSEvent) {
        isMouseInside = true
        update()
    }

    override func mouseExited(with event: NSEvent) {
        isMouseInside = false
        update()
    }

    @objc func update() {
        guard let table else { return }
        var hovered = -1
        if isMouseInside, let window = table.window {
            let point = table.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if table.visibleRect.contains(point) { hovered = table.row(at: point) }
        }
        table.enumerateAvailableRowViews { rowView, row in
            (rowView as? SelectionRowView)?.isHovered = row == hovered
        }
    }
}
