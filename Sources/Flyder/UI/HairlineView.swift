import AppKit

/// A 1pt separator line that fills exactly its frame. (`NSBox` separators draw their line
/// somewhere inside a taller frame, so the space around them came out uneven.)
@MainActor
final class HairlineView: NSView {
    enum Axis { case horizontal, vertical }
    private let axis: Axis

    init(_ axis: Axis = .horizontal) {
        self.axis = axis
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        axis == .horizontal
            ? NSSize(width: NSView.noIntrinsicMetric, height: 1)
            : NSSize(width: 1, height: NSView.noIntrinsicMetric)
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.separatorColor.cgColor
    }
}
