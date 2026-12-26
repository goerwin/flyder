import AppKit
import FlyderEditor

/// The bar above the editor for finding and replacing in the active file (F21): the search field,
/// the match count and arrows, and, when open, a second row to replace.
@MainActor
final class FindBarView: NSView {
    var onQueryChange: (() -> Void)?
    var onMove: ((FindDirection) -> Void)?
    var onReplace: ((String) -> Void)?
    var onReplaceAll: ((String) -> Void)?
    /// The replace row was opened or closed with its arrow.
    var onToggleReplace: (() -> Void)?
    var onClose: (() -> Void)?

    let search = SearchField(label: "Find")
    private let replacement = InputField(label: "Replace")
    private let status = NSTextField(labelWithString: "")
    private let replaceToggle = FlatButton(symbol: "chevron.right", label: "Toggle Replace")
    private let previousButton = FlatButton(symbol: "arrow.up", label: "Previous Match", shortcut: "⇧↩")
    private let nextButton = FlatButton(symbol: "arrow.down", label: "Next Match", shortcut: "↩")
    private let closeButton = FlatButton(symbol: "xmark", label: "Close Find", shortcut: "Escape")
    private let replaceButton = FlatButton(title: "Replace")
    private let replaceAllButton = FlatButton(title: "Replace All")
    private lazy var moveGroup = ButtonGroup([previousButton, nextButton])
    private lazy var replaceGroup = ButtonGroup([replaceButton, replaceAllButton])
    private let line = HairlineView()
    private var heightConstraint: NSLayoutConstraint!

    private static var padding: CGFloat { Zoom.size(6) }
    private static var rowGap: CGFloat { Zoom.size(4) }

    init() {
        super.init(frame: .zero)
        status.font = .monospacedDigitSystemFont(ofSize: Zoom.text(12), weight: .regular)
        status.textColor = Colors.secondaryText
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        search.onChange = { [weak self] in self?.onQueryChange?() }
        search.onCommand = { [weak self] in self?.searchCommand($0) ?? false }
        replacement.onCommand = { [weak self] in self?.replaceCommand($0) ?? false }
        previousButton.onPress = { [weak self] in self?.onMove?(.previous) }
        nextButton.onPress = { [weak self] in self?.onMove?(.next) }
        closeButton.onPress = { [weak self] in self?.onClose?() }
        replaceToggle.onPress = { [weak self] in self?.onToggleReplace?() }
        replaceButton.onPress = { [weak self] in self.map { $0.onReplace?($0.replacement.text) } }
        replaceAllButton.onPress = { [weak self] in self.map { $0.onReplaceAll?($0.replacement.text) } }

        for view in [replaceToggle, search, moveGroup, status, closeButton, replacement, replaceGroup, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        heightConstraint = heightAnchor.constraint(equalToConstant: height)
        // Wide enough to read a phrase, and never so wide that the buttons drift away from it.
        let searchWidth = search.widthAnchor.constraint(equalToConstant: Zoom.size(340))
        searchWidth.priority = .defaultLow + 1
        let minimumWidth = search.widthAnchor.constraint(greaterThanOrEqualToConstant: Zoom.size(140))
        minimumWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            heightConstraint,
            searchWidth,
            minimumWidth,
            replaceToggle.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.padding),
            search.topAnchor.constraint(equalTo: topAnchor, constant: Self.padding),
            search.leadingAnchor.constraint(equalTo: replaceToggle.trailingAnchor, constant: UISize.gap),
            moveGroup.leadingAnchor.constraint(equalTo: search.trailingAnchor, constant: UISize.gap),
            // Last, so the arrows stay put while the count changes.
            status.leadingAnchor.constraint(equalTo: moveGroup.trailingAnchor, constant: Zoom.size(10)),
            status.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: Zoom.size(-8)),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.padding),
            replacement.topAnchor.constraint(equalTo: search.bottomAnchor, constant: Self.rowGap),
            replacement.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            replacement.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            replaceGroup.leadingAnchor.constraint(equalTo: moveGroup.leadingAnchor),
            replaceGroup.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.padding),
            replaceGroup.centerYAnchor.constraint(equalTo: replacement.centerYAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor)
        ] + [replaceToggle, moveGroup, status, closeButton].map { $0.centerYAnchor.constraint(equalTo: search.centerYAnchor) })
        updateReplaceRow()
        show(FindStatus())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Shows the replace row.
    var isReplacing = false {
        didSet { if isReplacing != oldValue { updateReplaceRow() } }
    }

    private var height: CGFloat {
        Self.padding * 2 + UISize.medium.height + (isReplacing ? Self.rowGap + UISize.medium.height : 0) + 1
    }

    private func updateReplaceRow() {
        heightConstraint.constant = height
        for view in [replacement, replaceGroup] { view.isHidden = !isReplacing }
        replaceToggle.show(symbol: isReplacing ? "chevron.down" : "chevron.right")
    }

    /// Whether one of its fields has the keyboard.
    var hasKeyboard: Bool { search.hasKeyboard || replacement.hasKeyboard }

    func focusReplacement() { replacement.focus() }

    func show(_ found: FindStatus) {
        let count = "\(found.count)\(found.isLimited ? "+" : "")"
        let text = if search.query.text.isEmpty {
            ""
        } else if found.isInvalid {
            "Invalid regular expression"
        } else if found.count == 0 {
            found.isLimited ? "Too slow to search" : "No results"
        } else if let current = found.current {
            "\(current) of \(count)"
        } else {
            "\(count) result\(found.count == 1 ? "" : "s")"
        }
        for button in [previousButton, nextButton, replaceButton, replaceAllButton] { button.isEnabled = found.count > 0 }
        show(message: text)
    }

    func showReplaced(_ count: Int) { show(message: "\(count) replaced") }

    private func show(message: String) {
        guard message != status.stringValue else { return }
        status.stringValue = message
        // VoiceOver hears it while typing in the field.
        if !message.isEmpty {
            NSAccessibility.post(element: status, notification: .announcementRequested, userInfo: [.announcement: message])
        }
    }

    // MARK: Keyboard

    private func searchCommand(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)): onMove?(isShiftDown ? .previous : .next)
        case #selector(cancelOperation(_:)): onClose?()
        case #selector(insertTab(_:)) where isReplacing, #selector(insertBacktab(_:)) where isReplacing: replacement.focus()
        default: return false
        }
        return true
    }

    private func replaceCommand(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)): onReplace?(replacement.text)
        case #selector(cancelOperation(_:)): onClose?()
        case #selector(insertTab(_:)), #selector(insertBacktab(_:)): search.focus()
        default: return false
        }
        return true
    }

    /// Return and Shift+Return send the same command.
    private var isShiftDown: Bool { NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false }
}
