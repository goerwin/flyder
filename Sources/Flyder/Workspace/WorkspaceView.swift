import AppKit
import FlyderCore

/// Window layout, like VS Code: a full-width title bar (window controls and the
/// active file's full name), then the sidebar on the left and, to its right, the tab bar
/// and the active editor, and a full-width status bar at the bottom. The frame is
/// translucent. The `layout` setting (F32) picks cards, margins and hairlines.
@MainActor
final class WorkspaceView: NSVisualEffectView {
    static let titleBarHeight: CGFloat = 38
    static var tabBarHeight: CGFloat { Zoom.size(38) }

    static let sidebarWidthRange: ClosedRange<CGFloat> = 160...500

    let titleBar = TitleBarView()
    let tabBar = TabBarView()
    let statusBar = StatusBarView()
    private var statusHeight: NSLayoutConstraint!
    /// Files or folders dropped on the window.
    var onDropPaths: (([String]) -> Void)?
    /// Called while the user drags the sidebar edge, with the new width.
    var onSidebarResize: ((CGFloat) -> Void)?
    /// Behind everything: the solid background (window opacity), the accent tint and glow.
    private let frameBackground = FrameBackgroundView()
    /// The sidebar, in its own card (fainter than the editor's) in the cards layout.
    private let sidebarSlot = CardView()
    private var sidebarLeading: NSLayoutConstraint!
    /// Hairlines of the flush layout: under the title bar, above the status bar, right of the sidebar.
    /// The horizontal ones are drawn inside the title and status bars, whose background is the
    /// same across the window: the separator color is translucent, so over the sidebar and the
    /// editor it would come out as two shades.
    private let titleLine = HairlineView()
    private let statusLine = HairlineView()
    private let sidebarLine = HairlineView()
    /// Left of the right panel, like `sidebarLine`.
    private let rightLine = HairlineView()
    private let resizeHandle = SidebarResizeHandle()
    private var sidebarWidth: NSLayoutConstraint!
    static var rightPanelWidth: CGFloat { Zoom.size(340) }
    /// Holds the folder search panel (F28), on the right below the title bar, in a card like the sidebar's.
    private let rightSlot = CardView()
    private var rightWidth: NSLayoutConstraint!
    private var rightTrailing: NSLayoutConstraint!
    /// Margins and cards of the current layout.
    private var geometry = Geometry(.cards)
    /// The card around the tab bar and the editor.
    private let card = CardView()
    /// The card's left edge: `geometry.gap` after the sidebar, or on the hidden one's spot.
    private var cardLeading: NSLayoutConstraint!
    private var cardTrailing: NSLayoutConstraint!
    private var handleCenter: NSLayoutConstraint!
    /// Holds the tab bar and the editor, inside the card.
    private let mainColumn = NSView()
    private var editor: NSView?
    /// Holds a bar above the editor, like "Changed on disk" (F23).
    private let barSlot = BarSlot()
    /// Below it, the find bar (F21).
    private let findSlot = BarSlot()

    init() {
        super.init(frame: .zero)
        blendingMode = .behindWindow
        state = .followsWindowActiveState
        registerForDraggedTypes([.fileURL])
        for view in [frameBackground, titleBar, sidebarSlot, card, rightSlot, titleLine, statusLine, sidebarLine, rightLine, resizeHandle, statusBar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        mainColumn.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(mainColumn)
        cardLeading = card.leadingAnchor.constraint(equalTo: sidebarSlot.trailingAnchor)
        for view in [tabBar, barSlot, findSlot] {
            view.translatesAutoresizingMaskIntoConstraints = false
            mainColumn.addSubview(view)
        }
        statusHeight = statusBar.heightAnchor.constraint(equalToConstant: StatusBarView.height)
        sidebarWidth = sidebarSlot.widthAnchor.constraint(equalToConstant: 0)
        sidebarSlot.isHidden = true
        rightWidth = rightSlot.widthAnchor.constraint(equalToConstant: 0)
        rightSlot.isHidden = true
        resizeHandle.isHidden = true
        resizeHandle.onDrag = { [weak self] x in
            guard let self else { return }
            let maxWidth = min(Self.sidebarWidthRange.upperBound, bounds.width - 300)
            let width = min(max(x - geometry.margin, Self.sidebarWidthRange.lowerBound), max(maxWidth, Self.sidebarWidthRange.lowerBound))
            sidebarWidth.constant = width
            onSidebarResize?(width)
        }
        sidebarLeading = sidebarSlot.leadingAnchor.constraint(equalTo: leadingAnchor)
        cardTrailing = card.trailingAnchor.constraint(equalTo: rightSlot.leadingAnchor)
        rightTrailing = rightSlot.trailingAnchor.constraint(equalTo: trailingAnchor)
        // In the gap between the sidebar and the editor.
        handleCenter = resizeHandle.centerXAnchor.constraint(equalTo: sidebarSlot.trailingAnchor)
        NSLayoutConstraint.activate([
            frameBackground.topAnchor.constraint(equalTo: topAnchor),
            frameBackground.bottomAnchor.constraint(equalTo: bottomAnchor),
            frameBackground.leadingAnchor.constraint(equalTo: leadingAnchor),
            frameBackground.trailingAnchor.constraint(equalTo: trailingAnchor),
            titleLine.bottomAnchor.constraint(equalTo: titleBar.bottomAnchor),
            titleLine.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleLine.trailingAnchor.constraint(equalTo: trailingAnchor),
            statusLine.topAnchor.constraint(equalTo: statusBar.topAnchor),
            statusLine.leadingAnchor.constraint(equalTo: leadingAnchor),
            statusLine.trailingAnchor.constraint(equalTo: trailingAnchor),
            sidebarLine.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            sidebarLine.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            sidebarLine.trailingAnchor.constraint(equalTo: sidebarSlot.trailingAnchor),
            sidebarLine.widthAnchor.constraint(equalToConstant: 1),
            rightLine.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            rightLine.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            rightLine.leadingAnchor.constraint(equalTo: rightSlot.leadingAnchor),
            rightLine.widthAnchor.constraint(equalToConstant: 1),
            titleBar.topAnchor.constraint(equalTo: topAnchor),
            titleBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            titleBar.heightAnchor.constraint(equalToConstant: Self.titleBarHeight),
            sidebarSlot.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            sidebarLeading,
            sidebarSlot.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            sidebarWidth,
            resizeHandle.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            resizeHandle.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            handleCenter,
            resizeHandle.widthAnchor.constraint(equalToConstant: Zoom.size(8)),
            card.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            cardLeading,
            cardTrailing,
            card.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            mainColumn.topAnchor.constraint(equalTo: card.topAnchor),
            mainColumn.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            mainColumn.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            mainColumn.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            rightSlot.topAnchor.constraint(equalTo: titleBar.bottomAnchor),
            rightSlot.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            rightTrailing,
            rightWidth,
            tabBar.topAnchor.constraint(equalTo: mainColumn.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: mainColumn.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: mainColumn.trailingAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: Self.tabBarHeight),
            barSlot.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            barSlot.leadingAnchor.constraint(equalTo: mainColumn.leadingAnchor),
            barSlot.trailingAnchor.constraint(equalTo: mainColumn.trailingAnchor),
            findSlot.topAnchor.constraint(equalTo: barSlot.bottomAnchor),
            findSlot.leadingAnchor.constraint(equalTo: mainColumn.leadingAnchor),
            findSlot.trailingAnchor.constraint(equalTo: mainColumn.trailingAnchor),
            statusBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: bottomAnchor),
            statusHeight
        ])
        apply(AppearanceConfig())
    }

    /// Margins and cards for a layout. Changing it only moves views; nothing extra is
    /// drawn per frame.
    private struct Geometry {
        /// Space between the window's left edge and the sidebar.
        var margin: CGFloat
        /// Space between the sidebar and the editor.
        var gap: CGFloat
        /// Space right of the editor.
        var trailing: CGFloat
        /// Corner radius of the sidebar's card; nil: no card.
        var sidebarRadius: CGFloat?
        /// Corner radius of the editor's card; nil: flat.
        var editorRadius: CGFloat?
        var hairlines: Bool

        init(_ layout: AppearanceConfig.Layout) {
            switch layout {
            case .cards: (margin, gap, trailing, sidebarRadius, editorRadius, hairlines) = (10, 10, 10, 9, 9, false)
            case .flush: (margin, gap, trailing, sidebarRadius, editorRadius, hairlines) = (0, 0, 0, nil, nil, true)
            // The editor's card keeps the cards layout's space on its right.
            case .editorCard, .glow: (margin, gap, trailing, sidebarRadius, editorRadius, hairlines) = (0, 0, 10, nil, 8, false)
            }
        }
    }

    func apply(_ appearance: AppearanceConfig) {
        geometry = Geometry(appearance.layout)
        sidebarLeading.constant = geometry.margin
        updateRightSpacing()
        handleCenter.constant = geometry.gap / 2
        sidebarSlot.style(background: geometry.sidebarRadius == nil ? nil : Colors.sidebarCard, radius: geometry.sidebarRadius)
        rightSlot.style(background: geometry.sidebarRadius == nil ? nil : Colors.sidebarCard, radius: geometry.sidebarRadius)
        card.style(background: Colors.card, radius: geometry.editorRadius)
        titleLine.isHidden = !geometry.hairlines
        statusLine.isHidden = !geometry.hairlines
        updateSidebarLine()
        frameBackground.apply(appearance)
        // A solid window doesn't need macOS to keep blurring what's behind it.
        state = appearance.windowOpacity >= 1 ? .inactive : .followsWindowActiveState
        if !sidebarSlot.isHidden { cardLeading.constant = geometry.gap }
    }

    /// The right panel sits as far from the window's edge and the editor as the sidebar does.
    private func updateRightSpacing() {
        let isShown = !rightSlot.isHidden
        rightTrailing.constant = isShown ? -geometry.margin : 0
        cardTrailing.constant = isShown ? -geometry.gap : -geometry.trailing
        rightLine.isHidden = !geometry.hairlines || !isShown
    }

    private func updateSidebarLine() {
        sidebarLine.isHidden = !geometry.hairlines || sidebarSlot.isHidden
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
        cardLeading.constant = width == nil ? 0 : geometry.gap
        updateSidebarLine()
    }

    /// Shows `panel` on the right, or hides the right panel when nil.
    func showRightPanel(_ panel: NSView?) {
        rightSlot.subviews.forEach { $0.removeFromSuperview() }
        rightSlot.isHidden = panel == nil
        rightWidth.constant = panel == nil ? 0 : Self.rightPanelWidth
        updateRightSpacing()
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
    func showBar(_ bar: NSView?) { barSlot.show(bar) }

    /// Shows the find bar right above the editor, or removes it when nil.
    func showFindBar(_ bar: NSView?) { findSlot.show(bar) }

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
            view.topAnchor.constraint(equalTo: findSlot.bottomAnchor),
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
        label.font = .systemFont(ofSize: Zoom.text(12), weight: .medium)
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

/// A place for a bar, as tall as the bar in it, or nothing when it's empty.
@MainActor
private final class BarSlot: NSView {
    private lazy var isEmpty = heightAnchor.constraint(equalToConstant: 0)

    override init(frame: NSRect) {
        super.init(frame: frame)
        isEmpty.isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ bar: NSView?) {
        guard bar !== subviews.first else { return }
        subviews.forEach { $0.removeFromSuperview() }
        isEmpty.isActive = bar == nil
        guard let bar else { return }
        bar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bar)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: topAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }
}

/// A rounded, slightly lighter card (around the sidebar, and the tab bar and editor), or a
/// flat area when it has no radius.
@MainActor
private final class CardView: NSView {
    private var background: NSColor?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func style(background: NSColor?, radius: CGFloat?) {
        self.background = background
        layer?.cornerRadius = radius ?? 0
        layer?.borderWidth = radius == nil ? 0 : 1
        needsDisplay = true
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = background?.cgColor
        layer?.borderColor = Colors.cardBorder.cgColor
    }
}

/// The window's own background, over macOS's frosted glass: a solid color as opaque as
/// `windowOpacity`, an accent wash as strong as `tint`, and the glow layout's gradient.
/// Static layers, composited by the GPU; they're only redrawn when the settings change.
@MainActor
private final class FrameBackgroundView: NSView {
    private let solid = CALayer()
    private let wash = CALayer()
    private let glow = CAGradientLayer()
    private var settings = AppearanceConfig()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for sublayer in [solid, wash, glow] { layer?.addSublayer(sublayer) }
        // About 160 degrees: from the top left, fading out by 70% of the way down.
        glow.startPoint = CGPoint(x: 0.32, y: 1)
        glow.endPoint = CGPoint(x: 0.68, y: 0)
        glow.locations = [0, 0.7]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func apply(_ appearance: AppearanceConfig) {
        settings = appearance
        needsDisplay = true
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        solid.backgroundColor = Colors.windowBase.withAlphaComponent(settings.windowOpacity).cgColor
        wash.backgroundColor = Colors.accent.withAlphaComponent(0.14 * settings.tint).cgColor
        glow.isHidden = settings.layout != .glow
        glow.colors = [Colors.accent.withAlphaComponent(0.22).cgColor, Colors.accent.withAlphaComponent(0).cgColor]
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for sublayer in [solid, wash, glow] { sublayer.frame = bounds }
        CATransaction.commit()
    }
}
