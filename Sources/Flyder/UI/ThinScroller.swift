import AppKit

/// A thin scroller like Cursor's: a 10pt square thumb at 14% (20% on hover), with no rail.
/// It's always visible while there's something to scroll: it never uses macOS's overlay style
/// (which fades when idle), whatever the system's "Show scroll bars" setting is.
@MainActor
final class ThinScroller: NSScroller {
    static var width: CGFloat { Zoom.size(10) }
    private var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }

    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        width
    }

    /// Scroll views with this scroller always use the legacy (always visible) style.
    override class var isCompatibleWithOverlayScrollers: Bool { false }

    /// The thumb spans the scroller's full width. (Overlay scrollers otherwise draw a
    /// narrower thumb, sized by macOS.)
    override func rect(for part: NSScroller.Part) -> NSRect {
        let rect = super.rect(for: part)
        guard part == .knob || part == .knobSlot else { return rect }
        return bounds.height > bounds.width
            ? NSRect(x: bounds.minX, y: rect.minY, width: bounds.width, height: rect.height)
            : NSRect(x: rect.minX, y: bounds.minY, width: rect.width, height: bounds.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        drawKnob()
    }

    override func drawKnob() {
        let knob = rect(for: .knob)
        guard usableParts == .allScrollerParts, !knob.isEmpty else { return }
        (isHovered ? Colors.scrollbarThumbHover : Colors.scrollbarThumb).setFill()
        knob.fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
}

extension NSScrollView {
    /// Uses `ThinScroller` for both directions.
    func useThinScrollers() {
        verticalScroller = ThinScroller()
        horizontalScroller = ThinScroller()
    }
}
