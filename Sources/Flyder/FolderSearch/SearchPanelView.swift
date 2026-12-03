import AppKit
import FlyderCore

/// The Cmd+Shift+F panel (F28): a search field, match options, and results grouped by file.
@MainActor
final class SearchPanelView: NSView, NSOutlineViewDataSource, NSOutlineViewDelegate, NSSearchFieldDelegate {
    var onSearch: ((SearchOptions) -> Void)?
    /// A match was chosen: its file (relative path) and line.
    var onOpenMatch: ((String, LineMatch) -> Void)?
    var onClose: (() -> Void)?

    private let field = NSSearchField()
    private let caseButton = SearchPanelView.toggle("Aa", label: "Match Case")
    private let wordButton = SearchPanelView.toggle("ab", label: "Match Whole Word")
    private let regexButton = SearchPanelView.toggle(".*", label: "Use Regular Expression")
    private let summary = NSTextField(labelWithString: "")
    private let closeButton = NSButton(
        image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close Search")!, target: nil, action: nil
    )
    private let outline = ResultsOutlineView()
    private let hover = RowHover()
    private let scrollView = NSScrollView()
    private var files: [FileItem] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        field.placeholderString = "Search in folder"
        field.font = .systemFont(ofSize: Zoom.text(13))
        field.delegate = self
        field.sendsSearchStringImmediately = false
        field.sendsWholeSearchString = false
        field.setAccessibilityLabel("Search in folder")
        for button in [caseButton, wordButton, regexButton] {
            button.target = self
            button.action = #selector(search)
        }
        summary.font = .systemFont(ofSize: Zoom.text(11))
        summary.textColor = Colors.secondaryText
        summary.lineBreakMode = .byTruncatingTail
        summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let column = NSTableColumn(identifier: .init("match"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .plain
        outline.selectionHighlightStyle = .none  // SelectionRowView draws it.
        outline.backgroundColor = .clear
        outline.rowHeight = Zoom.size(22)
        outline.indentationPerLevel = Zoom.size(10)
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(clicked)
        outline.onReturn = { [unowned self] in activate(outline.item(atRow: outline.selectedRow)) }
        outline.onEscape = { [unowned self] in onClose?() }
        outline.onUpFromTop = { [unowned self] in
            outline.deselectAll(nil)
            window?.makeFirstResponder(field)
        }
        outline.setAccessibilityLabel("Search results")
        scrollView.documentView = outline
        hover.attach(to: outline)
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.useThinScrollers()
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false

        closeButton.isBordered = false
        closeButton.contentTintColor = Colors.secondaryText
        closeButton.symbolConfiguration = .init(pointSize: Zoom.text(11), weight: .medium)
        closeButton.toolTip = "Close (Escape)"
        closeButton.target = self
        closeButton.action = #selector(close)

        let options = NSStackView(views: [caseButton, wordButton, regexButton, summary])
        options.spacing = 4
        for view in [field, options, closeButton, scrollView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: topAnchor, constant: Zoom.size(10)),
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(12)),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Zoom.size(-12)),
            options.topAnchor.constraint(equalTo: field.bottomAnchor, constant: Zoom.size(6)),
            options.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            options.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: Zoom.size(-4)),
            closeButton.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            closeButton.centerYAnchor.constraint(equalTo: options.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: Zoom.size(20)),
            closeButton.heightAnchor.constraint(equalToConstant: Zoom.size(20)),
            scrollView.topAnchor.constraint(equalTo: options.bottomAnchor, constant: Zoom.size(6)),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(1)),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func toggle(_ title: String, label: String) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.setButtonType(.pushOnPushOff)
        button.bezelStyle = .accessoryBarAction
        button.font = .monospacedSystemFont(ofSize: Zoom.text(11), weight: .regular)
        button.toolTip = label
        button.setAccessibilityLabel(label)
        return button
    }

    /// Focuses the field, optionally replacing its text, and searches.
    func focus(prefill: String?) {
        if let prefill, !prefill.isEmpty { field.stringValue = prefill }
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
        search()
    }

    func showSearching() { summary.stringValue = "Searching..." }

    func show(_ results: SearchResults) {
        files = results.files.map(FileItem.init)
        outline.reloadData()
        outline.expandItem(nil, expandChildren: true)
        let count = results.matchCount
        summary.stringValue = field.stringValue.isEmpty ? ""
            : count == 0 ? "No results"
            : "\(count)\(results.isLimited ? "+" : "") result\(count == 1 ? "" : "s") in \(results.files.count) file\(results.files.count == 1 ? "" : "s")"
        // VoiceOver hears the count change while typing in the field.
        if !summary.stringValue.isEmpty {
            NSAccessibility.post(element: summary, notification: .announcementRequested, userInfo: [.announcement: summary.stringValue])
        }
    }

    func showError(_ message: String) {
        files = []
        outline.reloadData()
        summary.stringValue = message
    }

    @objc private func search() {
        onSearch?(SearchOptions(
            text: field.stringValue,
            caseSensitive: caseButton.state == .on,
            wholeWord: wordButton.state == .on,
            regex: regexButton.state == .on
        ))
    }

    @objc private func close() { onClose?() }

    @objc private func clicked() { activate(outline.item(atRow: outline.clickedRow)) }

    /// Opens a match, or opens or closes a file's matches.
    private func activate(_ item: Any?) {
        switch item {
        case let match as MatchItem: onOpenMatch?(match.path, match.match)
        case let file as FileItem: outline.isItemExpanded(file) ? outline.collapseItem(file) : outline.expandItem(file)
        default: break
        }
    }

    /// Down in the field: the keyboard goes to the results, on the first match, like VS Code.
    private func focusResults() {
        guard let row = (0..<outline.numberOfRows).first(where: { outline.item(atRow: $0) is MatchItem }) else { return }
        outline.selectRowIndexes([row], byExtendingSelection: false)
        outline.scrollRowToVisible(row)
        window?.makeFirstResponder(outline)
    }

    // MARK: NSSearchFieldDelegate

    func controlTextDidChange(_ notification: Notification) { search() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)):
            onClose?()
        case #selector(NSResponder.insertNewline(_:)):
            // Enter opens the first match.
            if let match = files.first?.matches.first { onOpenMatch?(match.path, match.match) }
        case #selector(NSResponder.moveDown(_:)):
            focusResults()
        default:
            return false
        }
        return true
    }

    // MARK: NSOutlineViewDataSource, NSOutlineViewDelegate

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? FileItem)?.matches.count ?? (item == nil ? files.count : 0)
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? FileItem)?.matches[index] ?? files[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { item is FileItem }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? { SelectionRowView() }

    func outlineView(_ outlineView: NSOutlineView, didAdd rowView: NSTableRowView, forRow row: Int) { hover.update() }
    func outlineView(_ outlineView: NSOutlineView, didRemove rowView: NSTableRowView, forRow row: Int) { hover.update() }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let cell = outlineView.makeView(withIdentifier: ResultCell.identifier, owner: nil) as? ResultCell ?? ResultCell()
        switch item {
        case let file as FileItem: cell.show(file: file.path, count: file.matches.count)
        case let match as MatchItem: cell.show(match.match)
        default: break
        }
        return cell
    }

    private final class FileItem: NSObject {
        let path: String
        let matches: [MatchItem]

        init(_ file: FileMatches) {
            path = file.path
            matches = file.matches.map { MatchItem(path: file.path, match: $0) }
        }
    }

    private final class MatchItem: NSObject {
        let path: String
        let match: LineMatch

        init(path: String, match: LineMatch) {
            self.path = path
            self.match = match
        }
    }
}

/// The results list: Return opens the selected row, Escape closes the panel, and Up on the
/// first row goes back to the field.
@MainActor
private final class ResultsOutlineView: NSOutlineView {
    var onReturn: (() -> Void)?
    var onEscape: (() -> Void)?
    var onUpFromTop: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: onReturn?()  // Return, Enter
        case 53: onEscape?()
        case 126 where selectedRow <= 0: onUpFromTop?()
        default: super.keyDown(with: event)
        }
    }
}

/// A file row (name, folder, match count) or a match row (the line, matches highlighted).
@MainActor
private final class ResultCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("SearchResult")
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        // One line: a long path or line ends in "…" (the full text is in the tooltip).
        label.maximumNumberOfLines = 1
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(2)),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Zoom.size(-8)),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// On the row and its text, so it shows anywhere on the row.
    private func showToolTip(_ text: String) {
        toolTip = text
        label.toolTip = text
    }

    func show(file path: String, count: Int) {
        let name = (path as NSString).lastPathComponent
        let folder = (path as NSString).deletingLastPathComponent
        let text = NSMutableAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: Zoom.text(12), weight: .medium), .foregroundColor: NSColor.labelColor])
        let muted: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: Zoom.text(11)), .foregroundColor: Colors.secondaryText]
        if !folder.isEmpty { text.append(NSAttributedString(string: "  " + folder, attributes: muted)) }
        text.append(NSAttributedString(string: "  \(count)", attributes: muted))
        text.truncateTail()
        label.attributedStringValue = text
        showToolTip(path)
        setAccessibilityLabel("\(path), \(count) matches")
    }

    func show(_ match: LineMatch) {
        let preview = match.preview()
        let text = NSMutableAttributedString(string: preview.text, attributes: [.font: NSFont.systemFont(ofSize: Zoom.text(12)), .foregroundColor: NSColor.labelColor])
        text.highlight(preview.ranges, with: Colors.matchHighlight)
        text.truncateTail()
        label.attributedStringValue = text
        let line = match.text.trimmingCharacters(in: .whitespaces)
        // Minified files can have huge lines; a tooltip only needs the start.
        showToolTip(line.count > 500 ? String(line.prefix(500)) + "…" : line)
        setAccessibilityLabel("Line \(match.line): \(match.text)")
    }
}
