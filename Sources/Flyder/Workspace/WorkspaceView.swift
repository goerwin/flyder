import AppKit

/// Window layout, like VS Code: a full-width title bar (window controls and the
/// active file's full name), then the sidebar card on the left and, to its right, a rounded
/// card holding the tab bar and the active editor, and a full-width status bar at the
/// bottom. The frame is translucent; the cards are a little lighter.
@MainActor
final class WorkspaceView: NSVisualEffectView {
    static let titleBarHeight: CGFloat = 38
    static let tabBarHeight: CGFloat = 38

    static let sidebarWidthRange: ClosedRange<CGFloat> = 160...500

    let titleBar = TitleBarView()
    let tabBar = TabBarView()
    let statusBar = StatusBarView()
    private var statusHeight: NSLayoutConstraint!
    /// Files or folders dropped on the window.
    var onDropPaths: (([String]) -> Void)?
    /// Called while the user drags the sidebar edge, with the new width.
    var onSidebarResize: ((CGFloat) -> Void)?
    /// The sidebar's own card, fainter than the editor's.
    private let sidebarSlot = CardView(background: Colors.sidebarCard)
    private let resizeHandle = SidebarResizeHandle()
    private var sidebarWidth: NSLayoutConstraint!
    static let rightPanelWidth: CGFloat = 340
    /// Holds the folder search panel (F28), on the right below the title bar.
    private let rightSlot = NSView()
    private var rightWidth: NSLayoutConstraint!
    /// Space between the cards, and between them and the window's edges.
    static let cardMargin: CGFloat = 10
    /// The rounded card around the tab bar and the editor.
    private let card = CardView(background: Colors.card)
    /// The card's left edge: `cardMargin` after the sidebar card, or on the hidden one's spot.
    private var cardLeading: NSLayoutConstraint!
    /// Holds the tab bar and the editor, inside the card.
    private let mainColumn = NSView()
    private var editor: NSView?
    /// Holds a bar above the editor, like "Changed on disk" (F23).
    private let barSlot = NSView()
    private var barHeight: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        blendingMode = .behindWindow
        state = .followsWindowActiveState
        registerForDraggedTypes([.fileURL])
        for view in [titleBar, sidebarSlot, card, rightSlot, resizeHandle, statusBar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        mainColumn.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(mainColumn)
        cardLeading = card.leadingAnchor.constraint(equalTo: sidebarSlot.trailingAnchor)
        for view in [tabBar, barSlot] {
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
            let width = min(max(x - Self.cardMargin, Self.sidebarWidthRange.lowerBound), max(maxWidth, Self.sidebarWidthRange.lowerBound))
            sidebarWidth.constant = width
            onSidebarResize?(width)
        }
        NSLayoutConstraint.activate([
            titleBar.topAnchor.constraint(equalTo: topAnchor),
            titleBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            titleBar.heightAnchor.constraint(equalToConstant: Self.titleBarHeight),
            sidebarSlot.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            sidebarSlot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.cardMargin),
            sidebarSlot.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            sidebarWidth,
            resizeHandle.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            resizeHandle.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            // In the gap between the two cards.
            resizeHandle.centerXAnchor.constraint(equalTo: sidebarSlot.trailingAnchor, constant: Self.cardMargin / 2),
            resizeHandle.widthAnchor.constraint(equalToConstant: 8),
            card.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            cardLeading,
            card.trailingAnchor.constraint(equalTo: rightSlot.leadingAnchor, constant: -Self.cardMargin),
            card.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            mainColumn.topAnchor.constraint(equalTo: card.topAnchor),
            mainColumn.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            mainColumn.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            mainColumn.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            rightSlot.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            rightSlot.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            rightSlot.trailingAnchor.constraint(equalTo: trailingAnchor),
            rightWidth,
            tabBar.topAnchor.constraint(equalTo: mainColumn.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: mainColumn.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: mainColumn.trailingAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: Self.tabBarHeight),
            barSlot.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            barSlot.leadingAnchor.constraint(equalTo: mainColumn.leadingAnchor),
            barSlot.trailingAnchor.constraint(equalTo: mainColumn.trailingAnchor),
            barHeight,
            statusBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: bottomAnchor),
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
        cardLeading.constant = width == nil ? 0 : Self.cardMargin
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
            view.bottomAnchor.constraint(equalTo: mainColumn.bottomAnchor)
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

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = Colors.secondaryText
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            // Stay clear of the window controls on the left.
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 90),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -90)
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

}

/// A rounded, slightly lighter card (around the sidebar, and the tab bar and editor).
@MainActor
private final class CardView: NSView {
    private let background: NSColor

    init(background: NSColor) {
        self.background = background
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = background.cgColor
        layer?.borderColor = Colors.cardBorder.cgColor
    }
}
