import AppKit

/// Window layout, like VS Code: a full-width title bar (window controls and the
/// active file's full name), then the sidebar on the left and, to its right, the
/// tab bar above the active editor. The background is translucent.
@MainActor
final class WorkspaceView: NSVisualEffectView {
    static let titleBarHeight: CGFloat = 38
    static let tabBarHeight: CGFloat = 36

    static let sidebarWidthRange: ClosedRange<CGFloat> = 160...500

    let titleBar = TitleBarView()
    let tabBar = TabBarView()
    let statusBar = StatusBarView()
    private var statusHeight: NSLayoutConstraint!
    /// Files or folders dropped on the window.
    var onDropPaths: (([String]) -> Void)?
    /// Called while the user drags the sidebar edge, with the new width.
    var onSidebarResize: ((CGFloat) -> Void)?
    private let sidebarSlot = NSView()
    private let resizeHandle = SidebarResizeHandle()
    private var sidebarWidth: NSLayoutConstraint!
    static let rightPanelWidth: CGFloat = 340
    /// Holds the folder search panel (F28), on the right below the title bar.
    private let rightSlot = NSView()
    private var rightWidth: NSLayoutConstraint!
    /// Holds the tab bar and the editor, to the right of the sidebar.
    let mainColumn = NSView()
    private var editor: NSView?
    /// Holds a bar above the editor, like "Changed on disk" (F23).
    private let barSlot = NSView()
    private var barHeight: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        blendingMode = .behindWindow
        state = .followsWindowActiveState
        registerForDraggedTypes([.fileURL])
        for view in [titleBar, sidebarSlot, mainColumn, rightSlot, resizeHandle] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        for view in [tabBar, barSlot, statusBar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            mainColumn.addSubview(view)
        }
        barHeight = barSlot.heightAnchor.constraint(equalToConstant: 0)
        statusHeight = statusBar.heightAnchor.constraint(equalToConstant: StatusBarView.height)
        sidebarWidth = sidebarSlot.widthAnchor.constraint(equalToConstant: 0)
        sidebarSlot.isHidden = true
        rightWidth = rightSlot.widthAnchor.constraint(equalToConstant: 0)
        rightSlot.isHidden = true
        resizeHandle.isHidden = true
        resizeHandle.onDrag = { [weak self] x in
            guard let self else { return }
            let maxWidth = min(Self.sidebarWidthRange.upperBound, bounds.width - 300)
            let width = min(max(x, Self.sidebarWidthRange.lowerBound), max(maxWidth, Self.sidebarWidthRange.lowerBound))
            sidebarWidth.constant = width
            onSidebarResize?(width)
        }
        NSLayoutConstraint.activate([
            titleBar.topAnchor.constraint(equalTo: topAnchor),
            titleBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            titleBar.heightAnchor.constraint(equalToConstant: Self.titleBarHeight),
            sidebarSlot.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            sidebarSlot.leadingAnchor.constraint(equalTo: leadingAnchor),
            sidebarSlot.bottomAnchor.constraint(equalTo: bottomAnchor),
            sidebarWidth,
            resizeHandle.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            resizeHandle.bottomAnchor.constraint(equalTo: bottomAnchor),
            resizeHandle.centerXAnchor.constraint(equalTo: sidebarSlot.trailingAnchor),
            resizeHandle.widthAnchor.constraint(equalToConstant: 8),
            mainColumn.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            mainColumn.leadingAnchor.constraint(equalTo: sidebarSlot.trailingAnchor),
            mainColumn.trailingAnchor.constraint(equalTo: rightSlot.leadingAnchor),
            rightSlot.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            rightSlot.bottomAnchor.constraint(equalTo: bottomAnchor),
            rightSlot.trailingAnchor.constraint(equalTo: trailingAnchor),
            rightWidth,
            mainColumn.bottomAnchor.constraint(equalTo: bottomAnchor),
            tabBar.topAnchor.constraint(equalTo: mainColumn.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: mainColumn.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: mainColumn.trailingAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: Self.tabBarHeight),
            barSlot.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            barSlot.leadingAnchor.constraint(equalTo: mainColumn.leadingAnchor),
            barSlot.trailingAnchor.constraint(equalTo: mainColumn.trailingAnchor),
            barHeight,
            statusBar.leadingAnchor.constraint(equalTo: mainColumn.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: mainColumn.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: mainColumn.bottomAnchor),
            statusHeight
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Places the sidebar (once) on the left, below the title bar.
    func setSidebar(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        sidebarSlot.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: sidebarSlot.topAnchor),
            view.bottomAnchor.constraint(equalTo: sidebarSlot.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: sidebarSlot.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: sidebarSlot.trailingAnchor)
        ])
    }

    /// Shows the sidebar at `width`, or hides it when nil.
    func showSidebar(width: CGFloat?) {
        sidebarSlot.isHidden = width == nil
        resizeHandle.isHidden = width == nil
        sidebarWidth.constant = width ?? 0
    }

    /// Shows `panel` on the right, or hides the right panel when nil.
    func showRightPanel(_ panel: NSView?) {
        rightSlot.subviews.forEach { $0.removeFromSuperview() }
        rightSlot.isHidden = panel == nil
        rightWidth.constant = panel == nil ? 0 : Self.rightPanelWidth
        guard let panel else { return }
        panel.translatesAutoresizingMaskIntoConstraints = false
        rightSlot.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.topAnchor.constraint(equalTo: rightSlot.topAnchor),
            panel.bottomAnchor.constraint(equalTo: rightSlot.bottomAnchor),
            panel.leadingAnchor.constraint(equalTo: rightSlot.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: rightSlot.trailingAnchor)
        ])
    }

    /// Shows `bar` above the editor, or removes it when nil.
    func showBar(_ bar: NSView?) {
        guard bar !== barSlot.subviews.first else { return }
        barSlot.subviews.forEach { $0.removeFromSuperview() }
        barHeight.constant = bar == nil ? 0 : bar!.fittingSize.height
        guard let bar else { return }
        bar.translatesAutoresizingMaskIntoConstraints = false
        barSlot.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: barSlot.topAnchor),
            bar.bottomAnchor.constraint(equalTo: barSlot.bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: barSlot.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: barSlot.trailingAnchor)
        ])
    }

    /// Shows or hides the status bar under the editor (F24).
    func showStatusBar(_ isShown: Bool) {
        statusBar.isHidden = !isShown
        statusHeight.constant = isShown ? StatusBarView.height : 0
    }

    /// Shows `view` as the editor, replacing the previous one.
    func showEditor(_ view: NSView?) {
        guard view !== editor else { return }
        editor?.removeFromSuperview()
        editor = view
        guard let view else { return }
        view.translatesAutoresizingMaskIntoConstraints = false
        mainColumn.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: barSlot.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: mainColumn.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: mainColumn.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: statusBar.topAnchor)
        ])
    }

    // MARK: Dropping files

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedPaths(sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let paths = droppedPaths(sender)
        guard !paths.isEmpty else { return false }
        onDropPaths?(paths)
        return true
    }

    private func droppedPaths(_ sender: NSDraggingInfo) -> [String] {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        return urls?.map { $0.standardizedFileURL.path } ?? []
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
        label.textColor = Colors.secondaryText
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

/// The sidebar's right edge: a hairline that can be dragged to resize the sidebar.
@MainActor
private final class SidebarResizeHandle: NSView {
    /// The pointer's x in the superview while dragging.
    var onDrag: ((CGFloat) -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .columnResize)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let superview else { return }
        onDrag?(superview.convert(event.locationInWindow, from: nil).x)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.midX - 0.5, y: 0, width: 1, height: bounds.height).fill()
    }
}
