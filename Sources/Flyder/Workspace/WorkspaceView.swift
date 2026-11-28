import AppKit

/// Window layout, like VS Code: a full-width title bar (window controls and the
/// active file's full name), then the sidebar on the left and, to its right, the
/// tab bar above the active editor. The background is translucent.
@MainActor
final class WorkspaceView: NSVisualEffectView {
    static let titleBarHeight: CGFloat = 38
    static let tabBarHeight: CGFloat = 36

    let titleBar = TitleBarView()
    let tabBar = TabBarView()
    /// Holds the tab bar and the editor, to the right of the sidebar.
    let mainColumn = NSView()
    private var editor: NSView?

    init() {
        super.init(frame: .zero)
        blendingMode = .behindWindow
        state = .followsWindowActiveState
        for view in [titleBar, mainColumn] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        mainColumn.addSubview(tabBar)
        NSLayoutConstraint.activate([
            titleBar.topAnchor.constraint(equalTo: topAnchor),
            titleBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            titleBar.heightAnchor.constraint(equalToConstant: Self.titleBarHeight),
            mainColumn.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            mainColumn.leadingAnchor.constraint(equalTo: leadingAnchor),
            mainColumn.trailingAnchor.constraint(equalTo: trailingAnchor),
            mainColumn.bottomAnchor.constraint(equalTo: bottomAnchor),
            tabBar.topAnchor.constraint(equalTo: mainColumn.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: mainColumn.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: mainColumn.trailingAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: Self.tabBarHeight)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Shows `view` as the editor, replacing the previous one.
    func showEditor(_ view: NSView?) {
        guard view !== editor else { return }
        editor?.removeFromSuperview()
        editor = view
        guard let view else { return }
        view.translatesAutoresizingMaskIntoConstraints = false
        mainColumn.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: mainColumn.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: mainColumn.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: mainColumn.bottomAnchor)
        ])
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // HUD glass looks best in dark mode but turns muddy gray in light mode.
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        material = isDark ? .hudWindow : .popover
    }
}

/// The full-width top bar: drags the window, double-click zooms, and shows the
/// active file's full name and folder.
@MainActor
final class TitleBarView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let separator = NSBox()

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        separator.boxType = .separator
        for view in [label, separator] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            // Stay clear of the window controls on the left.
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 90),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -90),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var title: String {
        get { label.stringValue }
        set {
            label.stringValue = newValue
            setAccessibilityLabel(newValue)
        }
    }

    override var mouseDownCanMoveWindow: Bool { true }

    /// Follows System Settings > Desktop & Dock > "Double-click a window's title bar to".
    override func mouseUp(with event: NSEvent) {
        guard event.clickCount == 2 else { return }
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize": window?.performMiniaturize(nil)
        case "None": break
        default: window?.performZoom(nil)
        }
    }
}
