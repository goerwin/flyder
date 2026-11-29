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
        let reload = NSButton(title: "Reload", target: self, action: #selector(reload))
        let keep = NSButton(title: "Keep Mine", target: self, action: #selector(keepMine))
        for button in [reload, keep] {
            button.bezelStyle = .push
            button.controlSize = .small
        }
        let stack = NSStackView(views: [label, reload, keep])
        stack.spacing = 8
        stack.setCustomSpacing(12, after: label)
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

    @objc private func reload() { onReload?() }
    @objc private func keepMine() { onKeepMine?() }
}
