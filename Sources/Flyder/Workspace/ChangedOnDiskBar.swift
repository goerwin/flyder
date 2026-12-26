import AppKit

/// Shown above a tab with unsaved changes whose file changed on disk (F23).
@MainActor
final class ChangedOnDiskBar: NSView {
    static var height: CGFloat { Zoom.size(34) }

    var onReload: (() -> Void)?
    var onKeepMine: (() -> Void)?

    private let label = NSTextField(labelWithString: "")

    init(fileName: String) {
        super.init(frame: .zero)
        label.stringValue = "\"\(fileName)\" changed on disk."
        label.font = .systemFont(ofSize: Zoom.text(12))
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let reload = FlatButton(title: "Reload", size: .small)
        reload.onPress = { [weak self] in self?.onReload?() }
        let keep = FlatButton(title: "Keep Mine", size: .small)
        keep.onPress = { [weak self] in self?.onKeepMine?() }
        let stack = NSStackView(views: [label, ButtonGroup([reload, keep], size: .small)])
        stack.spacing = Zoom.size(12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(16)),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: Zoom.size(-12)),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(label.stringValue)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = Colors.selection.cgColor
        }
    }
}
