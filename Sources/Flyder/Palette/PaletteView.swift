import AppKit
import FlyderCore

/// The palette panel: a search field and fuzzy results (files or commands).
/// It covers the window with a transparent backdrop, so clicking outside closes it.
@MainActor
final class PaletteView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    struct Row {
        let title: String
        /// Matched character offsets in `title`.
        var highlights: [Range<Int>] = []
        /// Muted text after the title, like a file's folder.
        var detail = ""
        /// Shown on the right, like "⇧⌘S".
        var shortcut = ""
        /// Shown on hover, like a file's full path.
        var toolTip: String?
        let run: @MainActor () -> Void
    }

    static var width: CGFloat { Zoom.size(620) }
    static var rowHeight: CGFloat { Zoom.size(30) }
    static let maxVisibleRows = 12

    /// Rows for a query: right away when they're quick to find, so the list changes in the
    /// same frame as the typed letter, else later.
    enum Results {
        case now([Row])
        case later(@MainActor () async -> [Row])
    }

    /// Called on every keystroke.
    var search: (@MainActor (String) -> Results)?
    var onChoose: ((Row) -> Void)?
    var onClose: (() -> Void)?

    private let panel = NSVisualEffectView()
    private let field = NSTextField()
    private let separator = HairlineView()
    private let scrollView = NSScrollView()
    private let table = NSTableView()
    private let hover = RowHover()
    /// Shown instead of the list when a query finds nothing.
    private let emptyLabel = NSTextField(labelWithString: "No results")
    private var heightConstraint: NSLayoutConstraint!
    private var results: [Row] = []
    private var searchTask: Task<Void, Never>?
    /// The list still shows what an earlier query found.
    private var isOutdated = false
    /// Keys for the list pressed while it was outdated: they wait for the results of what was typed.
    private var waitingKeys: [Selector] = []
    private static let listKeys: Set<Selector> = [
        #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)),
        #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)),
        #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)),
        #selector(NSResponder.insertNewline(_:))
    ]

    init(placeholder: String) {
        super.init(frame: .zero)
        panel.material = .menu
        panel.blendingMode = .withinWindow
        panel.state = .active
        panel.wantsLayer = true
        panel.layer?.cornerRadius = 12
        panel.layer?.borderWidth = 1
        panel.layer?.borderColor = NSColor.separatorColor.cgColor
        shadow = NSShadow()
        panel.shadow = {
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 24
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
            return shadow
        }()

        field.placeholderString = placeholder
        field.font = .systemFont(ofSize: Zoom.text(15))
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        field.setAccessibilityLabel(placeholder)

        let column = NSTableColumn(identifier: .init("file"))
        table.addTableColumn(column)
        table.headerView = nil
        table.backgroundColor = .clear
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.style = .plain
        table.selectionHighlightStyle = .none  // SelectionRowView draws it.
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(openClickedRow)
        table.setAccessibilityLabel("Results")
        emptyLabel.font = .systemFont(ofSize: Zoom.text(13))
        emptyLabel.textColor = Colors.secondaryText
        emptyLabel.isHidden = true
        scrollView.documentView = table
        hover.attach(to: table)
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.useThinScrollers()
        scrollView.automaticallyAdjustsContentInsets = false

        panel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(panel)
        for view in [field, separator, scrollView, emptyLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            panel.addSubview(view)
        }
        heightConstraint = scrollView.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            panel.topAnchor.constraint(equalTo: topAnchor, constant: WorkspaceView.titleBarHeight + Zoom.size(8)),
            panel.centerXAnchor.constraint(equalTo: centerXAnchor),
            panel.widthAnchor.constraint(equalToConstant: Self.width).withPriority(.defaultHigh),
            panel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: Zoom.size(-32)),
            field.topAnchor.constraint(equalTo: panel.topAnchor, constant: Zoom.size(12)),
            field.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: Zoom.size(16)),
            field.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: Zoom.size(-16)),
            // Centers the search text between the panel's top and the line.
            separator.topAnchor.constraint(equalTo: field.bottomAnchor, constant: Zoom.size(11)),
            separator.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            // Row highlights (inset 8 sideways, 1 up and down, in their rows) end up 8pt from
            // the line and the panel's edges on every side.
            scrollView.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: Zoom.size(7)),
            scrollView.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: Zoom.size(-7)),
            // Where a row's title would be.
            emptyLabel.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            heightConstraint
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func focus() {
        window?.makeFirstResponder(field)
        runSearch()
    }

    /// Reruns the current query, e.g. after the file list refreshed. The row the user is on
    /// stays selected (a new query starts at the top).
    func refresh() { runSearch(keepingSelection: true) }

    func setQuery(_ query: String) {
        field.stringValue = query
        field.currentEditor()?.selectedRange = NSRange(location: (query as NSString).length, length: 0)
        runSearch()
    }

    /// An arrow over everything it covers, like a menu, since it opens over the editor's
    /// I-beam. The search field keeps its own I-beam.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { updateCursor(event) }
    override func mouseMoved(with event: NSEvent) { updateCursor(event) }

    private func updateCursor(_ event: NSEvent) {
        let point = field.convert(event.locationInWindow, from: nil)
        if !field.bounds.contains(point) { NSCursor.arrow.set() }
    }

    // Clicking the backdrop (anywhere outside the panel) closes the picker.
    override func mouseDown(with event: NSEvent) {
        if !panel.frame.contains(convert(event.locationInWindow, from: nil)) { onClose?() }
    }

    private func runSearch(keepingSelection: Bool = false) {
        let query = field.stringValue
        searchTask?.cancel()
        if !keepingSelection { waitingKeys = [] }
        let keepingSelection = keepingSelection && !isOutdated
        switch search?(query) {
        case .now(let rows):
            show(rows, keepingSelection: keepingSelection)
        case .later(let rows):
            isOutdated = !keepingSelection
            searchTask = Task { [weak self] in
                let results = await rows()
                guard !Task.isCancelled else { return }
                self?.show(results, keepingSelection: keepingSelection)
            }
        case nil:
            break
        }
    }

    private func show(_ results: [Row], keepingSelection: Bool = false) {
        let selected = keepingSelection && self.results.indices.contains(table.selectedRow) ? self.results[table.selectedRow] : nil
        self.results = results
        isOutdated = false
        let keys = waitingKeys
        waitingKeys = []
        table.reloadData()
        let isEmpty = results.isEmpty && !field.stringValue.isEmpty
        emptyLabel.isHidden = !isEmpty
        heightConstraint.constant = CGFloat(isEmpty ? 1 : min(results.count, Self.maxVisibleRows)) * Self.rowHeight
        if isEmpty { NSAccessibility.post(element: emptyLabel, notification: .announcementRequested, userInfo: [.announcement: emptyLabel.stringValue]) }
        guard !results.isEmpty else { return }
        let row = selected.flatMap { selected in results.firstIndex { $0.title == selected.title && $0.detail == selected.detail } } ?? 0
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
        // Not once the palette closed: with Escape during the search, or with one of these keys.
        for key in keys where window != nil { pressListKey(key) }
    }

    @objc private func openClickedRow() {
        guard table.clickedRow >= 0 else { return }
        onChoose?(results[table.clickedRow])
    }

    // MARK: NSTextFieldDelegate

    func controlTextDidChange(_ notification: Notification) { runSearch() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            onClose?()
        } else if !Self.listKeys.contains(selector) {
            return false
        } else if isOutdated {
            waitingKeys.append(selector)
        } else {
            pressListKey(selector)
        }
        return true
    }

    private func pressListKey(_ selector: Selector) {
        switch selector {
        // Up/Down wrap around: Down on the last result goes to the first, and Up on the first to the last.
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: 1, wrapping: true)
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -1, wrapping: true)
        // Page Down / Page Up (fn+arrows) move by a screenful, like VS Code.
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): moveSelection(by: rowsPerPage)
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): moveSelection(by: -rowsPerPage)
        case #selector(NSResponder.insertNewline(_:)):
            if results.indices.contains(table.selectedRow) { onChoose?(results[table.selectedRow]) }
        default: break
        }
    }

    /// Rows that fit in the list, less one so the old row stays in view.
    private var rowsPerPage: Int {
        max(Int(scrollView.contentView.bounds.height / Self.rowHeight) - 1, 1)
    }

    private func moveSelection(by offset: Int, wrapping: Bool = false) {
        guard !results.isEmpty else { return }
        let next = table.selectedRow + offset
        let row = wrapping ? (next % results.count + results.count) % results.count : min(max(next, 0), results.count - 1)
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    // MARK: NSTableViewDataSource, NSTableViewDelegate

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        SelectionRowView()
    }

    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) { hover.update() }
    func tableView(_ tableView: NSTableView, didRemove rowView: NSTableRowView, forRow row: Int) { hover.update() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: RowCell.identifier, owner: nil) as? RowCell ?? RowCell()
        cell.show(results[row])
        return cell
    }
}

/// One result: the title with matched letters highlighted, its detail, and its shortcut on the right.
/// Matches change the background only, never weight, so text never shifts (see FEATURES F13).
@MainActor
private final class RowCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("PaletteRow")
    private let label = NSTextField(labelWithString: "")
    private let shortcut = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        // One line: a long name and folder end in "…" (the full path is in the tooltip).
        label.maximumNumberOfLines = 1
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        shortcut.font = .systemFont(ofSize: Zoom.text(12))
        shortcut.textColor = Colors.secondaryText
        shortcut.setContentCompressionResistancePriority(.required, for: .horizontal)
        for view in [label, shortcut] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            // Lines up with the search text (16pt from the panel's edge), 8pt inside the highlight.
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(16)),
            label.trailingAnchor.constraint(lessThanOrEqualTo: shortcut.leadingAnchor, constant: Zoom.size(-12)),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcut.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Zoom.size(-16)),
            shortcut.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ row: PaletteView.Row) {
        let text = NSMutableAttributedString(string: row.title, attributes: [.font: NSFont.systemFont(ofSize: Zoom.text(13)), .foregroundColor: NSColor.labelColor])
        text.highlight(row.highlights, with: Colors.matchHighlight)
        if !row.detail.isEmpty {
            text.append(NSAttributedString(string: "   " + row.detail, attributes: [.font: NSFont.systemFont(ofSize: Zoom.text(12)), .foregroundColor: Colors.secondaryText]))
        }
        text.truncateTail()
        label.attributedStringValue = text
        // On the row and its text, so it shows anywhere on the row.
        toolTip = row.toolTip
        label.toolTip = row.toolTip
        shortcut.stringValue = row.shortcut
        setAccessibilityLabel([row.title, row.detail, row.shortcut].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

private extension NSLayoutConstraint {
    func withPriority(_ priority: NSLayoutConstraint.Priority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
