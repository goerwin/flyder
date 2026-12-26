import AppKit

/// One or more buttons in a box like the fields', with a line between them. Each button fills its
/// part of the box from line to line, so a hovered one has no gap around it.
@MainActor
final class ButtonGroup: ControlBox {
    /// - Parameter buttons: of the group's size.
    init(_ buttons: [FlatButton], size: UISize = .medium) {
        super.init(size: size)
        // The box's rounded corners cut the buttons at the ends.
        layer?.masksToBounds = true
        for button in buttons {
            button.isInGroup = true
            add(button)
            button.topAnchor.constraint(equalTo: topAnchor).isActive = true
        }
        buttons.first?.leadingAnchor.constraint(equalTo: leadingAnchor).isActive = true
        buttons.last?.trailingAnchor.constraint(equalTo: trailingAnchor).isActive = true
        // Neighbors share the line between them, as the ones at the ends include the box's
        // border. That keeps what's in each button exactly in the middle of its lines.
        for (button, next) in zip(buttons, buttons.dropFirst()) {
            let line = GroupDivider()
            add(line)
            NSLayoutConstraint.activate([
                next.leadingAnchor.constraint(equalTo: button.trailingAnchor, constant: -1),
                line.leadingAnchor.constraint(equalTo: next.leadingAnchor),
                line.widthAnchor.constraint(equalToConstant: 1),
                line.topAnchor.constraint(equalTo: topAnchor, constant: 1),
                line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1)
            ])
        }
    }

    private func add(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
    }
}

/// Like the box's border.
@MainActor
private final class GroupDivider: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Colors.cardBorder.cgColor }
    /// Presses go to the button under it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
