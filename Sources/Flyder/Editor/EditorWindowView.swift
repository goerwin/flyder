import AppKit

/// Window content: a translucent background, a slim top bar (the tab bar in M2)
/// next to the window controls, and the editor below it.
@MainActor
final class EditorWindowView: NSVisualEffectView {
    static let topBarHeight: CGFloat = 38

    private let titleLabel = NSTextField(labelWithString: "")
    private let dirtyDot = NSView()

    init(editor: NSView) {
        super.init(frame: .zero)
        blendingMode = .behindWindow
        state = .followsWindowActiveState

        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingMiddle

        dirtyDot.wantsLayer = true
        dirtyDot.layer?.cornerRadius = 3
        dirtyDot.layer?.backgroundColor = NSColor.secondaryLabelColor.cgColor
        dirtyDot.isHidden = true

        for view in [editor, titleLabel, dirtyDot] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.topBarHeight / 2),
            titleLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -200),
            dirtyDot.widthAnchor.constraint(equalToConstant: 6),
            dirtyDot.heightAnchor.constraint(equalToConstant: 6),
            dirtyDot.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
            dirtyDot.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            editor.topAnchor.constraint(equalTo: topAnchor, constant: Self.topBarHeight),
            editor.leadingAnchor.constraint(equalTo: leadingAnchor),
            editor.trailingAnchor.constraint(equalTo: trailingAnchor),
            editor.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var title: String {
        get { titleLabel.stringValue }
        set { titleLabel.stringValue = newValue }
    }

    var isDirty: Bool {
        get { !dirtyDot.isHidden }
        set { dirtyDot.isHidden = !newValue }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // HUD glass looks best in dark mode but turns muddy gray in light mode.
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        material = isDark ? .hudWindow : .popover
        // CGColors don't follow light/dark changes on their own.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            dirtyDot.layer?.backgroundColor = NSColor.secondaryLabelColor.cgColor
        }
    }
}
