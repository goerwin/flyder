import AppKit

/// The app's button: an icon, words, or an icon and words. It has no border: a background shows
/// when it's hovered, pressed or on, so it never changes size. See `UISize` for when to put it in
/// a `ButtonGroup`.
@MainActor
final class FlatButton: NSButton {
    private let size: UISize
    /// It stays on or off when pressed.
    private let isToggle: Bool
    /// In a `ButtonGroup` the background fills the button's whole part of the box.
    var isInGroup = false
    var onPress: (() -> Void)?
    private var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }

    /// Only an icon, in a square.
    /// - Parameter label: the tooltip and what VoiceOver says.
    convenience init(symbol: String, label: String, shortcut: String = "", size: UISize = .medium) {
        self.init(label: label, size: size)
        toolTip = shortcut.isEmpty ? label : "\(label) (\(shortcut))"
        imagePosition = .imageOnly
        show(symbol: symbol)
        widthAnchor.constraint(equalToConstant: size.height).isActive = true
    }

    /// Words, with an icon before them if there's a `symbol`.
    convenience init(title: String, symbol: String? = nil, size: UISize = .medium) {
        self.init(label: title, size: size)
        self.title = title
        font = .systemFont(ofSize: size.text)
        if let symbol {
            imagePosition = .imageLeading
            imageHugsTitle = true
            show(symbol: symbol)
        }
        widthAnchor.constraint(equalToConstant: (cell!.cellSize.width + size.padding * 2).rounded(.up)).isActive = true
    }

    /// An option inside a field that's on or off, like "Aa" for Match Case, in a square.
    static func toggle(_ title: String, label: String) -> FlatButton {
        let button = FlatButton(label: label, size: .small, isToggle: true)
        button.toolTip = label
        button.title = title
        button.font = .monospacedSystemFont(ofSize: button.size.text, weight: .regular)
        button.widthAnchor.constraint(equalToConstant: button.size.height).isActive = true
        return button
    }

    private init(label: String, size: UISize, isToggle: Bool = false) {
        self.size = size
        self.isToggle = isToggle
        super.init(frame: .zero)
        setButtonType(isToggle ? .pushOnPushOff : .momentaryChange)
        isBordered = false
        contentTintColor = Colors.secondaryText
        // `draw` shows whether it's on or pressed; the cell would add its own look. A toggle's cell
        // still has to show its state somehow (by its title, which is the same when it's on), or
        // VoiceOver takes it for a plain button.
        (cell as? NSButtonCell)?.showsStateBy = isToggle ? .contentsCellMask : []
        (cell as? NSButtonCell)?.highlightsBy = []
        setAccessibilityLabel(label)
        target = self
        action = #selector(press)
        heightAnchor.constraint(equalToConstant: size.height).isActive = true
        // `cursorUpdate`: an arrow, also over a text field's I-beam.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .cursorUpdate, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Changes the icon.
    func show(symbol: String) {
        let configuration = NSImage.SymbolConfiguration(pointSize: size.text, weight: .medium)
        image = imagePosition == .imageOnly
            ? .centeredSymbol(symbol, configuration: configuration, side: size.height)
            : NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }

    @objc private func press() { onPress?() }

    /// Icons come with their own insets, which would make the button bigger than its size.
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

    override var isEnabled: Bool { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        if let background {
            let radius = isInGroup ? 0 : size.cornerRadius
            background.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        }
        super.draw(dirtyRect)
    }

    private var background: NSColor? {
        // macOS flips the state of every button on each press, not only of toggles.
        if isToggle, state == .on { return Colors.matchHighlight }
        guard isEnabled else { return nil }
        return isHighlighted ? Colors.selection : isHovered ? Colors.hover : nil
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func cursorUpdate(with event: NSEvent) { NSCursor.arrow.set() }

    /// The mouse doesn't "exit" a button that goes away under it, like the find bar's close button.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        isHovered = false
    }
}
