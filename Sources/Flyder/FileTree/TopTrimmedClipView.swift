import AppKit

/// A clip view that never scrolls above `hiddenTop`, so empty space at the top of the
/// list stays out of view.
final class TopTrimmedClipView: NSClipView {
    var hiddenTop: CGFloat = 0 {
        didSet {
            guard hiddenTop != oldValue else { return }
            scroll(to: constrainBoundsRect(bounds).origin)
            enclosingScrollView?.reflectScrolledClipView(self)
        }
    }

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        // The list is flipped: y grows downward.
        rect.origin.y = max(rect.origin.y, hiddenTop)
        return rect
    }
}
