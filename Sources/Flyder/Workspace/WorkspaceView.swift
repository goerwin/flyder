import AppKit

/// Window content: a translucent background, the tab bar in the top strip
/// next to the window controls, and the active editor below it.
@MainActor
final class WorkspaceView: NSVisualEffectView {
    static let topBarHeight: CGFloat = 38

    let tabBar = TabBarView()
    private var editor: NSView?

    init() {
        super.init(frame: .zero)
        blendingMode = .behindWindow
        state = .followsWindowActiveState
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tabBar)
        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: Self.topBarHeight)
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
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor, constant: Self.topBarHeight),
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // HUD glass looks best in dark mode but turns muddy gray in light mode.
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        material = isDark ? .hudWindow : .popover
    }
}
