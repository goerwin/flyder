import AppKit

/// The thin bar under the editor (F24): an unsaved dot and the cursor's line and column.
@MainActor
final class StatusBarView: NSView {
    static let height: CGFloat = 24

    private let dot = NSTextField(labelWithString: "●")
    private let position = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        dot.font = .systemFont(ofSize: 9)
        dot.textColor = Colors.secondaryText
        dot.setAccessibilityLabel("Unsaved")
        position.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        position.textColor = Colors.secondaryText
        let stack = NSStackView(views: [dot, position])
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        update(position: nil, isDirty: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// - Parameter position: e.g. "Ln 12, Col 5"; nil when no file is open.
    func update(position text: String?, isDirty: Bool) {
        if position.stringValue != text ?? "" { position.stringValue = text ?? "" }
        dot.isHidden = !isDirty || text == nil
    }
}
