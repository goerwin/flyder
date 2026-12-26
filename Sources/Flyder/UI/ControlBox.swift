import AppKit

/// The rounded box of fields (`InputField`) and buttons (`ButtonGroup`).
@MainActor
class ControlBox: NSView {
    let size: UISize

    /// The border lights up, for a field with the keyboard.
    var isFocused = false { didSet { if isFocused != oldValue { needsDisplay = true } } }

    init(size: UISize) {
        self.size = size
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = size.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        heightAnchor.constraint(equalToConstant: size.height).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = Colors.hover.cgColor
        layer?.borderColor = (isFocused ? Colors.accent : Colors.cardBorder).cgColor
    }
}
