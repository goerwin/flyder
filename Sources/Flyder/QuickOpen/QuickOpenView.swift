import AppKit
import FlyderCore

/// The Cmd+P file picker (F27): a floating panel with a search field and fuzzy results.
/// It covers the window with a transparent backdrop, so clicking outside closes it.
@MainActor
final class QuickOpenView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    static let width: CGFloat = 620
    static let rowHeight: CGFloat = 30
    static let maxVisibleRows = 12

    /// Returns matches for a query. Called on every keystroke.
    var search: ((String) async -> [FileMatch])?
    var onOpen: ((FileMatch) -> Void)?
    var onClose: (() -> Void)?

    private let panel = NSVisualEffectView()
    private let field = NSTextField()
    private let separator = NSBox()
    private let scrollView = NSScrollView()
    private let table = NSTableView()
    private var heightConstraint: NSLayoutConstraint!
    private var results: [FileMatch] = []
    private var searchTask: Task<Void, Never>?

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
        field.font = .systemFont(ofSize: 15)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        field.setAccessibilityLabel(placeholder)
        separator.boxType = .separator

        let column = NSTableColumn(identifier: .init("file"))
        table.addTableColumn(column)
        table.headerView = nil
        table.backgroundColor = .clear
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.style = .plain
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(openClickedRow)
        table.setAccessibilityLabel("Files")
        scrollView.documentView = table
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false

        panel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(panel)
        for view in [field, separator, scrollView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            panel.addSubview(view)
        }
        heightConstraint = scrollView.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            panel.topAnchor.constraint(equalTo: topAnchor, constant: WorkspaceView.titleBarHeight + 8),
            panel.centerXAnchor.constraint(equalTo: centerXAnchor),
            panel.widthAnchor.constraint(equalToConstant: Self.width).withPriority(.defaultHigh),
            panel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -32),
            field.topAnchor.constraint(equalTo: panel.topAnchor, constant: 12),
            field.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
            field.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
            separator.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 10),
            separator.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 6),
            scrollView.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -6),
            scrollView.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -6),
            heightConstraint
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func focus() {
        window?.makeFirstResponder(field)
        runSearch()
    }

    /// Reruns the current query, e.g. after the file list refreshed.
    func refresh() { runSearch() }

    // Clicking the backdrop (anywhere outside the panel) closes the picker.
    override func mouseDown(with event: NSEvent) {
        if !panel.frame.contains(convert(event.locationInWindow, from: nil)) { onClose?() }
    }

    private func runSearch() {
        let query = field.stringValue
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            guard let results = await self?.search?(query), !Task.isCancelled else { return }
            self?.show(results)
        }
    }

    private func show(_ results: [FileMatch]) {
        self.results = results
        table.reloadData()
        heightConstraint.constant = CGFloat(min(results.count, Self.maxVisibleRows)) * Self.rowHeight
        if !results.isEmpty {
            table.selectRowIndexes([0], byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
    }

    @objc private func openClickedRow() {
        guard table.clickedRow >= 0 else { return }
        onOpen?(results[table.clickedRow])
    }

    // MARK: NSTextFieldDelegate

    func controlTextDidChange(_ notification: Notification) { runSearch() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: 1)
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -1)
        case #selector(NSResponder.insertNewline(_:)):
            if results.indices.contains(table.selectedRow) { onOpen?(results[table.selectedRow]) }
        case #selector(NSResponder.cancelOperation(_:)): onClose?()
        default: return false
        }
        return true
    }

    private func moveSelection(by offset: Int) {
        guard !results.isEmpty else { return }
        let row = min(max(table.selectedRow + offset, 0), results.count - 1)
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    // MARK: NSTableViewDataSource, NSTableViewDelegate

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        SelectionRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: .init("FileCell"), owner: nil) as? FileCell ?? FileCell()
        cell.show(results[row])
        return cell
    }
}

/// One result: the file name with matched letters highlighted, then its folder.
/// Matches change the background only, never weight, so text never shifts (see FEATURES F13).
@MainActor
private final class FileCell: NSTableCellView {
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = .init("FileCell")
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ match: FileMatch) {
        let path = match.path as NSString
        let name = path.lastPathComponent
        let folder = path.deletingLastPathComponent
        let nameStart = match.path.count - name.count
        let text = NSMutableAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
        for range in match.highlights where range.upperBound > nameStart {
            let lower = max(range.lowerBound - nameStart, 0)
            text.addAttribute(.backgroundColor, value: Palette.matchHighlight, range: NSRange(location: lower, length: range.upperBound - nameStart - lower))
        }
        if !folder.isEmpty {
            text.append(NSAttributedString(string: "   " + folder, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: Palette.secondaryText]))
        }
        label.attributedStringValue = text
        setAccessibilityLabel(match.path)
    }
}

private extension NSLayoutConstraint {
    func withPriority(_ priority: NSLayoutConstraint.Priority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
