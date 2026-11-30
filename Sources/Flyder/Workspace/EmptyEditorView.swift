import AppKit

/// Shown in place of the editor when a window has no tabs: what to do next and its shortcut,
/// like VS Code's empty editor.
@MainActor
final class EmptyEditorView: NSView {
    struct Hint: Equatable {
        let title: String
        /// Like "⌘P"; may be empty when the config removed it.
        let shortcut: String
    }

    private let stack = NSStackView()

    init() {
        super.init(frame: .zero)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Zoom.size(10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var hints: [Hint] = []

    func show(_ hints: [Hint]) {
        guard hints != self.hints else { return }
        self.hints = hints
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for hint in hints {
            let title = NSTextField(labelWithString: hint.title)
            let shortcut = NSTextField(labelWithString: hint.shortcut)
            for label in [title, shortcut] {
                label.font = .systemFont(ofSize: Zoom.text(13))
                label.textColor = Colors.secondaryText
            }
            shortcut.alignment = .right
            shortcut.widthAnchor.constraint(equalToConstant: Zoom.size(56)).isActive = true
            let row = NSStackView(views: [title, shortcut])
            row.spacing = Zoom.size(24)
            row.distribution = .fill
            title.widthAnchor.constraint(equalToConstant: Zoom.size(130)).isActive = true
            row.setAccessibilityElement(true)
            row.setAccessibilityRole(.staticText)
            row.setAccessibilityLabel(hint.shortcut.isEmpty ? hint.title : "\(hint.title), \(hint.shortcut)")
            stack.addArrangedSubview(row)
        }
    }
}
