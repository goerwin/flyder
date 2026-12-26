import AppKit
import FlyderCore

/// The Cmd+Shift+F panel (F28): a search field, match options, and results grouped by file.
@MainActor
final class SearchPanelView: NSView, NSOutlineViewDataSource, NSOutlineViewDelegate {
    var onSearch: ((SearchOptions) -> Void)?
    /// A match was chosen: its file (relative path) and line.
    var onOpenMatch: ((String, LineMatch) -> Void)?
    var onClose: (() -> Void)?

    private let field = SearchField(label: "Search in folder")
    private let summary = NSTextField(labelWithString: "")
    private let closeButton = FlatButton(symbol: "xmark", label: "Close Search", shortcut: "Escape")
    private let outline = ResultsOutlineView()
    private let hints = KeyHintsView([(["↑", "↓"], "Move"), (["Space"], "Preview"), (["↩"], "Open")])
    private let hover = RowHover()
    private let scrollView = NSScrollView()
    private var files: [FileItem] = []
    /// The same for every row, so all lines start at the same place.
    private var numberWidth: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        field.onChange = { [weak self] in self?.search() }
        field.onCommand = { [weak self] in self?.fieldCommand($0) ?? false }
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
        outline.rowHeight = ResultRow.height
        outline.intercellSpacing = .zero
        outline.indentationPerLevel = 0  // ResultCell places everything.
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(clicked)
        outline.onReturn = { [unowned self] in activate(outline.item(atRow: outline.selectedRow)) }
        outline.onSpace = { [unowned self] in previewSelected() }
        outline.onEscape = { [unowned self] in onClose?() }
        outline.onUpFromTop = { [unowned self] in
            outline.deselectAll(nil)
            field.focus()
        }
        outline.setAccessibilityLabel("Search results")
        scrollView.documentView = outline
        hover.attach(to: outline)
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.useThinScrollers()
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false

        closeButton.onPress = { [weak self] in self?.onClose?() }

        for view in [field, closeButton, summary, scrollView, hints] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: topAnchor, constant: Zoom.size(10)),
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(12)),
            field.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -UISize.gap),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Zoom.size(-8)),
            closeButton.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            // Its own row, always there, so the results don't move when the count shows.
            summary.topAnchor.constraint(equalTo: field.bottomAnchor, constant: Zoom.size(8)),
            summary.leadingAnchor.constraint(equalTo: field.leadingAnchor, constant: Zoom.size(2)),
            summary.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Zoom.size(-12)),
            summary.heightAnchor.constraint(equalToConstant: Zoom.size(14)),
            scrollView.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: Zoom.size(6)),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(1)),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: hints.topAnchor),
            hints.leadingAnchor.constraint(equalTo: leadingAnchor),
            hints.trailingAnchor.constraint(equalTo: trailingAnchor),
            hints.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Focuses the field and searches, for the editor's selected text when there is some.
    func focus(selection: String) {
        field.fill(with: selection)
        field.focus()
        search()
    }

    func showSearching() { summary.stringValue = "Searching..." }

    func show(_ results: SearchResults) {
        files = results.files.map(FileItem.init)
        let lastLine = results.files.flatMap(\.matches).map(\.line).max() ?? 0
        numberWidth = ResultRow.numberWidth(lastLine: lastLine)
        outline.reloadData()
        outline.expandItem(nil, expandChildren: true)
        let count = results.matchCount
        summary.stringValue = field.query.text.isEmpty ? ""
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

    private func search() {
        let query = field.query
        onSearch?(SearchOptions(text: query.text, caseSensitive: query.caseSensitive, wholeWord: query.wholeWord, regex: query.regex))
    }

    @objc private func clicked() { activate(outline.item(atRow: outline.clickedRow)) }

    /// Opens a match, or opens or closes a file's matches.
    private func activate(_ item: Any?) {
        switch item {
        case let match as MatchItem: onOpenMatch?(match.path, match.match)
        case let file as FileItem: outline.isItemExpanded(file) ? outline.collapseItem(file) : outline.expandItem(file)
        default: break
        }
    }

    /// Space: opens the selected match (a file's first one) and keeps the keyboard in the
    /// results, to skim through them, like in the sidebar.
    private func previewSelected() {
        let item = outline.item(atRow: outline.selectedRow)
        guard let match = item as? MatchItem ?? (item as? FileItem)?.matches.first else { return }
        onOpenMatch?(match.path, match.match)
        window?.makeFirstResponder(outline)
    }

    /// Down in the field: the keyboard goes to the results, on the first match, like VS Code.
    private func focusResults() {
        guard let row = (0..<outline.numberOfRows).first(where: { outline.item(atRow: $0) is MatchItem }) else { return }
        outline.selectRowIndexes([row], byExtendingSelection: false)
        outline.scrollRowToVisible(row)
        window?.makeFirstResponder(outline)
    }

    private func fieldCommand(_ selector: Selector) -> Bool {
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

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let row = SelectionRowView()
        row.topSpace = topSpace(of: item)
        return row
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { ResultRow.height + topSpace(of: item) }

    /// Space above every file but the first, to set the files apart.
    private func topSpace(of item: Any) -> CGFloat {
        guard let file = item as? FileItem, file !== files.first else { return 0 }
        return ResultRow.fileGap
    }

    func outlineView(_ outlineView: NSOutlineView, didAdd rowView: NSTableRowView, forRow row: Int) { hover.update() }
    func outlineView(_ outlineView: NSOutlineView, didRemove rowView: NSTableRowView, forRow row: Int) { hover.update() }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        switch item {
        case let file as FileItem:
            let cell = outlineView.makeView(withIdentifier: FileCell.identifier, owner: nil) as? FileCell ?? FileCell()
            cell.show(file: file.path, count: file.matches.count)
            return cell
        case let match as MatchItem:
            let cell = outlineView.makeView(withIdentifier: MatchCell.identifier, owner: nil) as? MatchCell ?? MatchCell()
            cell.show(match.match, numberWidth: numberWidth)
            return cell
        default:
            return nil
        }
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

/// The results list: Return opens the selected row, Space previews it, Escape closes the panel, and Up on the
/// first row goes back to the field.
@MainActor
private final class ResultsOutlineView: NSOutlineView {
    var onReturn: (() -> Void)?
    var onSpace: (() -> Void)?
    var onEscape: (() -> Void)?
    var onUpFromTop: (() -> Void)?

    /// Cells take the whole row, and place their content themselves.
    override func frameOfCell(atColumn column: Int, row: Int) -> NSRect { rect(ofRow: row) }

    /// The arrow that opens and closes a file, in line with its name.
    override func frameOfOutlineCell(atRow row: Int) -> NSRect {
        guard level(forRow: row) == 0 else { return .zero }
        let row = rect(ofRow: row)
        return NSRect(x: ResultRow.arrowX, y: row.maxY - ResultRow.height, width: ResultRow.arrowWidth, height: ResultRow.height)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: onReturn?()  // Return, Enter
        case 49: onSpace?()
        case 53: onEscape?()
        case 126 where selectedRow <= 0: onUpFromTop?()
        default: super.keyDown(with: event)
        }
    }
}
