import AppKit

/// A one-line text field in a box that lights up while it has the keyboard, with room for `small`
/// buttons inside it, on the right.
@MainActor
final class InputField: ControlBox, NSTextFieldDelegate {
    var onChange: (() -> Void)?
    /// A key with a meaning of its own (Return, Escape, arrows). Returns whether it was used.
    var onCommand: ((Selector) -> Bool)?

    private let field = FocusReportingField()

    /// - Parameter label: the placeholder and what VoiceOver says.
    init(label: String, buttons: [FlatButton] = []) {
        super.init(size: .medium)
        field.placeholderString = label
        field.setAccessibilityLabel(label)
        field.font = .systemFont(ofSize: Zoom.text(13))
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.onFocus = { [weak self] in self?.isFocused = true }

        let stack = NSStackView(views: buttons)
        stack.spacing = Zoom.size(2)
        for view in [field, stack] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(7)),
            field.trailingAnchor.constraint(equalTo: stack.leadingAnchor, constant: Zoom.size(-4)),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            // As far from the box's right edge as from its top and bottom.
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -(size.height - UISize.small.height) / 2),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    var text: String {
        get { field.stringValue }
        set { field.stringValue = newValue }
    }

    /// Whether typing goes to this field.
    var hasKeyboard: Bool { field.currentEditor() != nil }

    /// Gives it the keyboard, with its text selected.
    func focus() {
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(field) }

    // MARK: NSTextFieldDelegate

    func controlTextDidChange(_ notification: Notification) { onChange?() }
    func controlTextDidEndEditing(_ notification: Notification) { isFocused = false }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        onCommand?(selector) ?? false
    }
}

/// Text fields tell their delegate when editing ends but not when the keyboard arrives.
@MainActor
private final class FocusReportingField: NSTextField {
    var onFocus: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocus?() }
        return accepted
    }
}
