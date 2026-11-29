import AppKit

/// A thin scroller like Cursor's: a 10pt square thumb at 14% (20% on hover) over the
/// content, with no rail. It's always an overlay scroller (it fades when idle), so lists keep
/// the same insets on both sides whether they scroll or not.
@MainActor
final class ThinScroller: NSScroller {
    static var width: CGFloat { Zoom.size(10) }
    private var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // macOS resets scroll views to the system's style when that setting changes.
        NotificationCenter.default.addObserver(
            self, selector: #selector(systemStyleDidChange),
            name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        width
    }

    @objc private func systemStyleDidChange() {
        // After the scroll view has applied the system's style.
        DispatchQueue.main.async { [weak self] in self?.enclosingScrollView?.scrollerStyle = .overlay }
    }

    override class var isCompatibleWithOverlayScrollers: Bool { true }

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
        scrollerStyle = .overlay
    }
}
