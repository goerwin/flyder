import AppKit

/// The tabs in the top strip, next to the window controls. Empty space drags the
/// window and double-click zooms it, like a title bar.
@MainActor
final class TabBarView: NSView {
    struct Item: Equatable {
        let id: UUID
        let title: String
        let isPreview: Bool
        let isDirty: Bool
        let isActive: Bool
    }

    static let minTabWidth: CGFloat = 90
    static let maxTabWidth: CGFloat = 220
    /// Every tab uses this font. The active tab differs only by color and background,
    /// never by weight, so tabs keep their size when the selection changes.
    static let font = NSFont.systemFont(ofSize: 12)

    var onSelect: ((UUID) -> Void)?
    var onClose: ((UUID) -> Void)?
    var onPromote: ((UUID) -> Void)?
    var onMove: ((UUID, Int) -> Void)?

    private let scrollView = NSScrollView()
    private let strip = FlippedView()
    private var tabViews: [TabItemView] = []
    private var items: [Item] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        scrollView.drawsBackground = false
        // Otherwise the scroll view pushes the tabs down below the (transparent) title bar.
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .none
        scrollView.documentView = strip
        addSubview(scrollView)
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel("Tabs")
    }

    override func accessibilityChildren() -> [Any]? { tabViews }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseUp(with event: NSEvent) {
        if event.clickCount == 2 { window?.performZoom(nil) }
    }

    func update(_ items: [Item]) {
        guard items != self.items else { return }
        let activeChanged = items.first(where: \.isActive)?.id != self.items.first(where: \.isActive)?.id
        self.items = items
        tabViews.forEach { $0.removeFromSuperview() }
        tabViews = items.map { item in
            let view = TabItemView(item: item)
            view.onSelect = { [weak self] in self?.onSelect?(item.id) }
            view.onClose = { [weak self] in self?.onClose?(item.id) }
            view.onPromote = { [weak self] in self?.onPromote?(item.id) }
            view.onDrag = { [weak self] x in self?.drag(item.id, to: x) }
            strip.addSubview(view)
            return view
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
        if activeChanged, let active = tabViews.first(where: { $0.item.isActive }) {
            strip.scrollToVisible(active.frame)
        }
    }

    override func layout() {
        super.layout()
        // Leave room for the close/minimize/zoom buttons.
        let leading = (window?.standardWindowButton(.zoomButton)?.frame.maxX ?? 70) + 14
        scrollView.frame = NSRect(x: leading, y: 0, width: max(bounds.width - leading - 8, 0), height: bounds.height)
        let widths = tabViews.map { min(max($0.fittingWidth, Self.minTabWidth), Self.maxTabWidth) }
        let total = widths.reduce(0, +)
        let available = scrollView.frame.width
        // Shrink tabs to fit before scrolling.
        let scale = total > available ? max(available / total, 0) : 1
        var x: CGFloat = 0
        for (view, width) in zip(tabViews, widths) {
            let width = max(width * scale, Self.minTabWidth)
            view.frame = NSRect(x: x, y: 6, width: width - 4, height: bounds.height - 12)
            x += width
        }
        strip.frame = NSRect(x: 0, y: 0, width: max(x, available), height: bounds.height)
    }

    /// Reorders by dropping `id` where the pointer (x in strip coordinates) ends up.
    private func drag(_ id: UUID, to x: CGFloat) {
        let target = tabViews.filter { $0.item.id != id }.filter { $0.frame.midX < x }.count
        onMove?(id, target)
        needsLayout = true
    }
}

@MainActor
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }
}

@MainActor
private final class TabItemView: NSView {
    let item: TabBarView.Item
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    var onPromote: (() -> Void)?
    var onDrag: ((CGFloat) -> Void)?

    private let label = NSTextField(labelWithString: "")
    private let closeButton = NSButton()
    private let dirtyDot = NSView()
    private var isHovered = false { didSet { updateState() } }
    private var dragStart: NSPoint?
    private var isDragging = false

    init(item: TabBarView.Item) {
        self.item = item
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7

        label.font = item.isPreview
            ? NSFontManager.shared.convert(TabBarView.font, toHaveTrait: .italicFontMask)
            : TabBarView.font
        label.stringValue = item.title
        label.lineBreakMode = .byTruncatingMiddle
        label.textColor = item.isActive ? .labelColor : .secondaryLabelColor

        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close Tab")?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        closeButton.isBordered = false
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(close)

        dirtyDot.wantsLayer = true
        dirtyDot.layer?.cornerRadius = 3.5

        for view in [label, closeButton, dirtyDot] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 4),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 16),
            closeButton.heightAnchor.constraint(equalToConstant: 16),
            dirtyDot.centerXAnchor.constraint(equalTo: closeButton.centerXAnchor),
            dirtyDot.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            dirtyDot.widthAnchor.constraint(equalToConstant: 7),
            dirtyDot.heightAnchor.constraint(equalToConstant: 7)
        ])
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(item.title)
        setAccessibilityValue(item.isActive ? 1 : 0)
        setAccessibilityHelp(item.isPreview ? "Preview" : (item.isDirty ? "Unsaved changes" : nil))
        updateState()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Measured with the regular font, so italic preview tabs take the same width.
    var fittingWidth: CGFloat {
        let titleWidth = (item.title as NSString).size(withAttributes: [.font: TabBarView.font]).width
        return ceil(titleWidth) + 12 + 4 + 16 + 6 + 4
    }

    override func accessibilityPerformPress() -> Bool {
        onSelect?()
        return true
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let alpha: CGFloat = item.isActive ? 0.12 : (isHovered ? 0.06 : 0)
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(alpha).cgColor
        dirtyDot.layer?.backgroundColor = NSColor.secondaryLabelColor.cgColor
    }

    private func updateState() {
        // The dirty dot turns into the close button on hover, like most editors.
        closeButton.isHidden = !(isHovered || (item.isActive && !item.isDirty))
        dirtyDot.isHidden = !item.isDirty || isHovered
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        dragStart = event.locationInWindow
        isDragging = false
        if event.clickCount == 2 { onPromote?() } else { onSelect?() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let dx = event.locationInWindow.x - dragStart.x
        if !isDragging && abs(dx) < 4 { return }
        isDragging = true
        frame.origin.x += event.deltaX
        layer?.zPosition = 1
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging { onDrag?(frame.midX) }
        dragStart = nil
        isDragging = false
    }

    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2 { onClose?() }
    }

    @objc private func close() { onClose?() }
}
