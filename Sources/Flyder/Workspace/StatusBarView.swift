import AppKit

/// The thin full-width bar at the bottom of the window (F24), under the editor card: a note
/// (e.g. highlighting is off), an unsaved dot, and the cursor's line and column.
@MainActor
final class StatusBarView: NSView {
    /// From the card's bottom edge to the window's, so the text sits midway between them.
    static var height: CGFloat { Zoom.size(28) }

    private let dot = NSTextField(labelWithString: "●")
    private let position = NSTextField(labelWithString: "")
    private let note = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        dot.font = .systemFont(ofSize: Zoom.text(9))
        dot.textColor = Colors.secondaryText
        dot.setAccessibilityLabel("Unsaved")
        position.font = .monospacedDigitSystemFont(ofSize: Zoom.text(11), weight: .regular)
        position.textColor = Colors.secondaryText
        note.font = .systemFont(ofSize: Zoom.text(11))
        note.textColor = Colors.secondaryText
        let stack = NSStackView(views: [note, dot, position])
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Zoom.size(-16)),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        update(position: nil, isDirty: false, note: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// - Parameters:
    ///   - position: e.g. "Ln 12, Col 5"; nil when no file is open.
    ///   - note: something worth knowing about the file, e.g. "Highlighting off (large file)".
    func update(position text: String?, isDirty: Bool, note: String?) {
        if position.stringValue != text ?? "" { position.stringValue = text ?? "" }
        dot.isHidden = !isDirty || text == nil
        self.note.stringValue = note ?? ""
        self.note.isHidden = note == nil
    }
}
