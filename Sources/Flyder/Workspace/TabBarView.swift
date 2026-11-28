import AppKit

/// The tabs above the editor.
@MainActor
final class TabBarView: NSView {
    struct Item: Equatable {
        let id: UUID
        let title: String
        /// Parent folder shown after the title when another tab has the same name.
        var hint: String?
        /// Shown on hover: the file's full path ("~/notes/a.md"), or nil for untitled tabs.
        var toolTip: String?
        let isPreview: Bool
        let isDirty: Bool
        let isActive: Bool
    }

    /// Tabs shrink to this (still readable) width before the strip starts scrolling.
    static let minTabWidth: CGFloat = 120
    /// Space between the bar's left edge and the first tab.
    static let edgeInset: CGFloat = 6
    /// Space between a tab and the lines above and below the bar (the line above belongs to
    /// the title bar; the one below is the bar's last point).
    static let tabInset: CGFloat = 5
    static let gap: CGFloat = 4
    /// Space before a tab's title, so titles start 16pt from the edge, like sidebar text.
    static let textInset: CGFloat = 10
    static let edgeFadeWidth: CGFloat = 44
    static let maxTabWidth: CGFloat = 220
    /// Every tab uses this font. The active tab differs only by color and background,
    /// never by weight, so tabs keep their size when the selection changes.
    static let font = NSFont.systemFont(ofSize: 12)

    var onSelect: ((UUID) -> Void)?
    var onClose: ((UUID) -> Void)?
    var onPromote: ((UUID) -> Void)?
    var onMove: ((UUID, Int) -> Void)?

    private let scrollView = TabScrollView()
    private let fadeMask = CAGradientLayer()
    private let strip = FlippedView()
    private var tabViews: [TabItemView] = []
    private var items: [Item] = []
    private let separator = HairlineView()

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
        addSubview(separator)
        // Fades the edges that have more tabs beyond them.
        scrollView.wantsLayer = true
        fadeMask.startPoint = CGPoint(x: 0, y: 0.5)
        fadeMask.endPoint = CGPoint(x: 1, y: 0.5)
        scrollView.layer?.mask = fadeMask
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateEdgeFade),
            name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel("Tabs")
    }

    override func accessibilityChildren() -> [Any]? { tabViews }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { false }

    func update(_ items: [Item]) {
        guard items != self.items else { return }
        let activeChanged = items.first(where: \.isActive)?.id != self.items.first(where: \.isActive)?.id
        self.items = items
        // Views are reused by tab, so a drag that started on a tab survives it becoming active.
        let existing = Dictionary(tabViews.map { ($0.item.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = Set(items.map(\.id))
        // Views of closed tabs show new ones (like a preview replaced by the next file), which
        // is cheaper than making new views.
        var unused = tabViews.filter { !ids.contains($0.item.id) }
        tabViews = items.map { item in
            if let view = existing[item.id] {
                view.item = item
                return view
            }
            if !unused.isEmpty {
                let view = unused.removeFirst()
                view.item = item
                return view
            }
            let view = TabItemView(item: item)
            view.onSelect = { [weak self, unowned view] in self?.onSelect?(view.item.id) }
            view.onClose = { [weak self, unowned view] in self?.onClose?(view.item.id) }
            view.onPromote = { [weak self, unowned view] in self?.onPromote?(view.item.id) }
            view.onDragMove = { [weak self, unowned view] x in self?.layoutTabs(animated: true, dragging: (view.item.id, x)) }
            view.onDragEnd = { [weak self, unowned view] x in self?.drop(view.item.id, at: x) }
            strip.addSubview(view)
            return view
        }
        unused.forEach { $0.removeFromSuperview() }
        needsLayout = true
        layoutSubtreeIfNeeded()
        if activeChanged, let active = tabViews.first(where: { $0.item.isActive }) {
            // Keep part of the neighboring tabs visible, so it's clear there are more.
            strip.scrollToVisible(active.frame.insetBy(dx: -Self.edgeFadeWidth, dy: 0))
        }
    }

    override func layout() {
        super.layout()
        let leading = Self.edgeInset
        scrollView.frame = NSRect(x: leading, y: 0, width: max(bounds.width - leading - 8, 0), height: bounds.height)
        separator.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)
        layoutTabs(animated: false)
        updateEdgeFade()
    }

    /// Each tab's slot width, shrunk to fit before the strip scrolls.
    private func slotWidths() -> [CGFloat] {
        // Sized to the name (plus the gap), so the space between titles is even.
        let widths = tabViews.map { min($0.fittingWidth, Self.maxTabWidth) + Self.gap }
        let total = widths.reduce(0, +)
        let available = scrollView.frame.width
        let scale = total > available ? max(available / total, 0) : 1
        return widths.map { max($0 * scale, min($0, Self.minTabWidth)) }
    }

    /// Where the dragged tab (`id`, centered at `midX`) would land among the others: past
    /// every tab whose center (in the order before the drag) it has crossed.
    private func dropIndex(of id: UUID, at midX: CGFloat, widths: [CGFloat]) -> Int {
        var x: CGFloat = 0
        var index = 0
        for (view, width) in zip(tabViews, widths) {
            if view.item.id != id, x + width / 2 < midX { index += 1 }
            x += width
        }
        return index
    }

    /// Places the tabs in order. While a tab is dragged, it follows the pointer and the
    /// others slide to make room where it would land.
    private func layoutTabs(animated: Bool, dragging: (id: UUID, midX: CGFloat)? = nil) {
        let widths = slotWidths()
        var order = Array(tabViews.indices)
        if let dragging, let index = tabViews.firstIndex(where: { $0.item.id == dragging.id }) {
            order.remove(at: index)
            order.insert(index, at: dropIndex(of: dragging.id, at: dragging.midX, widths: widths))
        }
        var x: CGFloat = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? 0.15 : 0
            for index in order {
                let view = tabViews[index]
                let frame = NSRect(x: x, y: Self.tabInset, width: widths[index] - Self.gap, height: bounds.height - 1 - 2 * Self.tabInset)
                x += widths[index]
                if view.item.id == dragging?.id {
                    view.frame.size = frame.size
                } else if animated {
                    view.animator().frame = frame
                } else {
                    view.frame = frame
                }
            }
        }
        strip.frame = NSRect(x: 0, y: 0, width: max(x, scrollView.frame.width), height: bounds.height)
    }

    @objc private func updateEdgeFade() {
        let visible = scrollView.contentView.bounds
        let width = max(visible.width, 1)
        let fade = Self.edgeFadeWidth / width
        let hasLeft = visible.minX > 1
        let hasRight = visible.maxX < strip.frame.width - 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fadeMask.frame = scrollView.bounds
        fadeMask.colors = [hasLeft ? NSColor.clear.cgColor : NSColor.black.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, hasRight ? NSColor.clear.cgColor : NSColor.black.cgColor]
        fadeMask.locations = [0, NSNumber(value: fade), NSNumber(value: 1 - fade), 1]
        CATransaction.commit()
    }

    /// Reorders by dropping `id` where its center (x in strip coordinates) ended up.
    private func drop(_ id: UUID, at midX: CGFloat) {
        onMove?(id, dropIndex(of: id, at: midX, widths: slotWidths()))
        needsLayout = true
    }
}

/// Lets a regular mouse wheel scroll the tabs sideways (trackpads already can).
@MainActor
private final class TabScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX), let documentView else {
            return super.scrollWheel(with: event)
        }
        let step = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 12
        var origin = contentView.bounds.origin
        origin.x = min(max(origin.x - step, 0), max(documentView.frame.width - contentView.bounds.width, 0))
        contentView.scroll(to: origin)
        reflectScrolledClipView(contentView)
    }
}

@MainActor
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

@MainActor
private final class TabItemView: NSView {
    /// Updating it restyles the tab in place, so a drag that started on it keeps going.
    var item: TabBarView.Item {
        didSet { if item != oldValue { show(item) } }
    }
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    var onPromote: (() -> Void)?
    /// While dragging, and on release: the tab's center x in the strip.
    var onDragMove: ((CGFloat) -> Void)?
    var onDragEnd: ((CGFloat) -> Void)?

    private let label = NSTextField(labelWithString: "")
    private let closeButton = NSButton()
    private let dirtyDot = NSView()
    /// Under the active tab when the accent details setting is on.
    private let accentBar = NSView()
    private var isHovered = false { didSet { updateState() } }
    private var dragStart: NSPoint?
    private var frameStartX: CGFloat = 0
    private var isDragging = false

    /// An ✕ drawn as two strokes, so it sits exactly in the middle of the button. (The SF
    /// Symbol's image has extra space below it, which put the ✕ half a point low.)
    private static let closeImage: NSImage = {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            let arm: CGFloat = 3.5
            let path = NSBezierPath()
            path.move(to: NSPoint(x: rect.midX - arm, y: rect.midY - arm))
            path.line(to: NSPoint(x: rect.midX + arm, y: rect.midY + arm))
            path.move(to: NSPoint(x: rect.midX - arm, y: rect.midY + arm))
            path.line(to: NSPoint(x: rect.midX + arm, y: rect.midY - arm))
            path.lineWidth = 1.5
            path.lineCapStyle = .round
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Close Tab"
        return image
    }()

    init(item: TabBarView.Item) {
        self.item = item
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6

        // One line, shortened in the middle (see `show`), never wrapped when the tab is squeezed.
        label.maximumNumberOfLines = 1

        closeButton.image = Self.closeImage
        closeButton.isBordered = false
        closeButton.contentTintColor = Colors.secondaryText
        closeButton.target = self
        closeButton.action = #selector(close)

        dirtyDot.wantsLayer = true
        dirtyDot.layer?.cornerRadius = 3.5

        accentBar.wantsLayer = true
        accentBar.layer?.cornerRadius = 1

        for view in [label, closeButton, dirtyDot, accentBar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TabBarView.textInset),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 4),
            // The ✕ ends as far from the right edge as the title's first letter starts from the left.
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 16),
            closeButton.heightAnchor.constraint(equalToConstant: 16),
            dirtyDot.centerXAnchor.constraint(equalTo: closeButton.centerXAnchor),
            dirtyDot.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            dirtyDot.widthAnchor.constraint(equalToConstant: 7),
            dirtyDot.heightAnchor.constraint(equalToConstant: 7),
            accentBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            accentBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            accentBar.bottomAnchor.constraint(equalTo: bottomAnchor),
            accentBar.heightAnchor.constraint(equalToConstant: 2)
        ])
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        show(item)
    }

    private func show(_ item: TabBarView.Item) {
        let font = item.isPreview
            ? NSFontManager.shared.convert(TabBarView.font, toHaveTrait: .italicFontMask)
            : TabBarView.font
        let text = NSMutableAttributedString(string: item.title, attributes: [
            .font: font, .foregroundColor: item.isActive ? NSColor.labelColor : Colors.secondaryText
        ])
        if let hint = item.hint {
            text.append(NSAttributedString(string: "  " + hint, attributes: [.font: font, .foregroundColor: NSColor.tertiaryLabelColor]))
        }
        // An attributed string's own paragraph style wins over the label's line break mode.
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
        label.attributedStringValue = text
        toolTip = item.toolTip
        setAccessibilityLabel(item.hint.map { "\(item.title) - \($0)" } ?? item.title)
        setAccessibilityValue(item.isActive ? 1 : 0)
        // The full path (also the hover tooltip), then the tab's state.
        let state = item.isPreview ? "Preview" : (item.isDirty ? "Unsaved changes" : nil)
        let help = [item.toolTip, state].compactMap { $0 }.joined(separator: ", ")
        setAccessibilityHelp(help.isEmpty ? nil : help)
        updateState()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Measured with the regular font, so italic preview tabs take the same width.
    var fittingWidth: CGFloat {
        let titleWidth = (item.title + (item.hint.map { "  " + $0 } ?? "") as NSString).size(withAttributes: [.font: TabBarView.font]).width
        return ceil(titleWidth) + TabBarView.textInset + 4 + 16 + 7
    }

    override func accessibilityPerformPress() -> Bool {
        onSelect?()
        return true
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = (item.isActive ? Colors.activeTab : isHovered ? Colors.subtleHover : .clear).cgColor
        dirtyDot.layer?.backgroundColor = Colors.secondaryText.cgColor
        accentBar.isHidden = !(item.isActive && Colors.appearance.accentDetails)
        accentBar.layer?.backgroundColor = Colors.accent.cgColor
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
        frameStartX = frame.origin.x
        isDragging = false
        if event.clickCount == 2 { onPromote?() } else { onSelect?() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let dx = event.locationInWindow.x - dragStart.x
        if !isDragging && abs(dx) < 4 { return }
        isDragging = true
        // Stays inside the strip.
        let maxX = (superview?.bounds.width ?? frame.maxX) - frame.width
        frame.origin.x = min(max(frameStartX + dx, 0), max(maxX, 0))
        layer?.zPosition = 1
        onDragMove?(frame.midX)
    }

    override func mouseUp(with event: NSEvent) {
        layer?.zPosition = 0
        if isDragging { onDragEnd?(frame.midX) }
        dragStart = nil
        isDragging = false
    }

    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2 { onClose?() }
    }

    @objc private func close() { onClose?() }
}
