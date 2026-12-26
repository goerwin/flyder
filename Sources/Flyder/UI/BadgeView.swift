import AppKit

/// A short text on a soft rounded background: a count, or a key.
@MainActor
final class BadgeView: NSView {
    private static var height: CGFloat { Zoom.size(18) }
    private let label = NSTextField(labelWithString: "")

    /// - Parameter cornerRadius: nil for fully round ends.
    init(_ text: String = "", cornerRadius: CGFloat? = nil) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius ?? Self.height / 2
        label.stringValue = text
        label.font = .monospacedDigitSystemFont(ofSize: Zoom.text(11), weight: .regular)
        label.textColor = Colors.secondaryText
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        // Around its text, but never narrower than the minimum.
        let width = widthAnchor.constraint(equalTo: label.widthAnchor, constant: Zoom.size(8))
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            width,
            heightAnchor.constraint(equalToConstant: Self.height),
            widthAnchor.constraint(greaterThanOrEqualToConstant: Zoom.size(20)),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Colors.selection.cgColor }
}
