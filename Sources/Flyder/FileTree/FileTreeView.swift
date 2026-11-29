import AppKit
import FlyderCore

/// The folder tree on the left of a folder window (F25).
/// Like Cursor: a click or Space previews a file and keeps the keyboard in the tree; a
/// double-click or Cmd+Down opens it for good; Return renames it in place.
@MainActor
final class FileTreeView: NSView, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    /// File operations from the right-click menu (F26). Paths are relative; "" is the root folder.
    enum FileAction: Equatable {
        case newFile(inFolder: String)
        case newFolder(inFolder: String)
        case revealInFinder(String)
        case copyPath(String)
        case copyRelativePath(String)
        case rename(String)
        case duplicate(String, isFolder: Bool)
        case trash(String)
    }

    /// Relative path of the file to open, and whether it's a preview.
    var onOpen: ((String, Bool) -> Void)?
    /// An in-place rename was typed: the relative path and the new name. Returns the
    /// renamed relative path, or nil if it wasn't renamed (the old name comes back).
    var onRename: ((String, String) -> String?)?
    /// A file or folder was dragged into a folder ("" is the root): relative paths. Returns
    /// whether it moved.
    var onMove: ((_ path: String, _ folder: String) -> Bool)?
    /// The set of expanded folders changed.
    var onExpandedChange: (() -> Void)?
    var onFileAction: ((FileAction) -> Void)?
    /// Reads what's on disk in a folder (relative path, "" is the root), to show
    /// gitignored files muted (F29). Called only for folders the user expands.
    var readFolder: ((String) -> [DirectoryEntry])?

    /// Expanded folders, relative to the window's folder.
    private(set) var expanded: Set<String>
    private let header = NSTextField(labelWithString: "")
    /// Shown instead of the tree when the folder is gone (F23).
    private let message = NSTextField(wrappingLabelWithString: "")
    private let outline = SidebarOutlineView()
    private let scrollView = NSScrollView()
    private let clipView = TopTrimmedClipView()
    private var roots: [Item] = []
    private var itemsByPath: [String: Item] = [:]
    private var revealedPath: String?
    /// The active file changed but wasn't in the tree yet (e.g. before the first listing),
    /// so the next `show` must expand its folders and scroll to it.
    private var needsReveal = false
    /// Expansion changes made by code (restoring, revealing) aren't the user's choice.
    private var isRestoring = false
    /// While a name is edited in place, a new listing waits, so the row isn't replaced.
    private var isRenaming = false
    private var pendingTree: [FileNode]?
    /// Selected after the next listing: a file just renamed.
    private var selectAfterReload: String?

    /// The window's folder (absolute), for the rows' full-path tooltips.
    private let folder: String

    /// - Parameter folder: the root folder; its name is shown above the tree (not clickable).
    init(folder: String, expanded: Set<String>) {
        self.folder = folder
        self.expanded = expanded
        super.init(frame: .zero)
        header.font = .systemFont(ofSize: Zoom.text(12), weight: .semibold)
        header.textColor = Colors.secondaryText
        header.lineBreakMode = .byTruncatingMiddle
        header.setAccessibilityRole(.staticText)
        title = (folder as NSString).lastPathComponent
        message.font = .systemFont(ofSize: Zoom.text(12))
        message.textColor = Colors.secondaryText
        message.isHidden = true
        let column = NSTableColumn(identifier: .init("name"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .sourceList
        outline.selectionHighlightStyle = .none  // SelectionRowView draws it.
        outline.backgroundColor = .clear
        outline.rowHeight = Zoom.size(26)
        outline.indentationPerLevel = Zoom.size(14)
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(clicked)
        outline.doubleAction = #selector(doubleClicked)
        outline.onReturn = { [weak self] in
            guard let self, let item = outline.item(atRow: outline.selectedRow) as? Item else { return }
            _ = beginRename(item.node.path)
        }
        outline.onSpace = { [weak self] in self?.openSelected(preview: true) }
        outline.onOpen = { [weak self] in self?.openSelected(preview: false) }
        outline.onTrash = { [weak self] in
            guard let self, let item = outline.item(atRow: outline.selectedRow) as? Item else { return }
            onFileAction?(.trash(item.node.path))
        }
        outline.menu = NSMenu()
        outline.menu?.delegate = self
        // Only rows dragged inside the tree drop on it. Files from Finder fall through to
        // the window, which opens them. Rows dragged out are files, for Finder or the editor.
        outline.registerForDraggedTypes([.flyderSidebarItem])
        outline.setDraggingSourceOperationMask(.move, forLocal: true)
        outline.setDraggingSourceOperationMask(.copy, forLocal: false)
        outline.setAccessibilityLabel("Files")
        scrollView.contentView = clipView
        scrollView.documentView = outline
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.useThinScrollers()
        scrollView.autohidesScrollers = true
        scrollView.wantsLayer = true
        scrollView.layer?.mask = edgeFade
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: Zoom.size(6), right: 0)
        for view in [header, scrollView, message] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            // On the same baseline as the tab titles beside it.
            header.topAnchor.constraint(equalTo: topAnchor, constant: Zoom.size(11)),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(16)),
            header.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: Zoom.size(-12)),
            // The folder name sits one row above the first row.
            scrollView.topAnchor.constraint(equalTo: header.centerYAnchor, constant: outline.rowHeight / 2),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            message.topAnchor.constraint(equalTo: header.bottomAnchor, constant: Zoom.size(12)),
            message.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            message.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Zoom.size(-16))
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The root folder's name, shown above the tree.
    /// Rows fade out near the list's top and bottom edges while scrolling, instead of being
    /// cut off sharply. At rest the fades only cover the rows' empty edges.
    private let edgeFade: CAGradientLayer = {
        let fade = CAGradientLayer()
        fade.colors = [NSColor.clear, .black, .black, .clear].map(\.cgColor)
        return fade
    }()

    private static var fadeHeight: CGFloat { Zoom.size(5) }
    /// Taller when nothing marks where the list ends (no card or line below it), so rows
    /// fade out there instead of being cut off.
    var bottomFadeHeight: CGFloat = fadeHeight {
        didSet {
            // Space below the last row, so at the end of the list it isn't faded.
            scrollView.contentInsets.bottom = max(bottomFadeHeight, 6)
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        let bounds = scrollView.bounds
        guard bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edgeFade.frame = bounds
        let top = min(Self.fadeHeight / bounds.height, 0.5)
        let bottom = min(bottomFadeHeight / bounds.height, 0.5)
        // The scroll view's layer is flipped: 0 is the list's top.
        edgeFade.locations = [0, top, 1 - bottom, 1].map { NSNumber(value: Double($0)) }
        CATransaction.commit()
    }

    var title: String {
        get { header.stringValue }
        set {
            header.stringValue = newValue
            header.setAccessibilityLabel("Folder \(newValue)")
        }
    }

    /// Shows `text` instead of the tree (e.g. the folder is gone), or the tree again when nil.
    func showMessage(_ text: String?) {
        message.stringValue = text ?? ""
        message.isHidden = text == nil
        scrollView.isHidden = text != nil
    }

    /// Replaces the tree, keeping expanded folders, the highlighted file and the scroll position.
    func show(_ tree: [FileNode]) {
        guard !isRenaming else { return pendingTree = tree }
        // While the tree has the keyboard, the row the user is on stays selected.
        let keyboardPath = window?.firstResponder === outline ? (outline.item(atRow: outline.selectedRow) as? Item)?.node.path : nil
        let scroll = scrollView.contentView.bounds.origin
        itemsByPath = [:]
        roots = items(listed: tree, in: "")
        isRestoring = true
        outline.reloadData()
        // The source list style starts its rows a little below the top (10pt on macOS 26).
        // Scroll that space out of view, so the first row sits one row below the folder name.
        if outline.numberOfRows > 0 { clipView.hiddenTop = outline.rect(ofRow: 0).minY }
        for path in expanded.sorted() {
            if let item = itemsByPath[path] { outline.expandItem(item) }
        }
        isRestoring = false
        expanded = expanded.filter { itemsByPath[$0] != nil }
        // Re-select the active file. Folders the user collapsed stay collapsed, unless the
        // active file changed since it was last shown in the tree.
        let revealed = revealedPath
        let isNew = needsReveal
        revealedPath = nil
        // Kept within the scrollable range, which starts below the hidden top space.
        clipView.scroll(to: clipView.constrainBoundsRect(NSRect(origin: scroll, size: clipView.bounds.size)).origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        reveal(revealed, scroll: isNew, expand: isNew)
        for path in [selectAfterReload, keyboardPath].compactMap({ $0 }) {
            guard let item = itemsByPath[path], case let row = outline.row(forItem: item), row >= 0 else { continue }
            if path == selectAfterReload { selectAfterReload = nil }
            outline.selectRowIndexes([row], byExtendingSelection: false)
            break
        }
    }

    /// Highlights the active file: expands its folders and scrolls it into view.
    func reveal(_ path: String?, scroll: Bool = true, expand: Bool = true) {
        // The same file again: nothing to do, unless the selection moved off it while the
        // tree didn't have the keyboard (a reload). With the keyboard, the user's row stays.
        let selected = (outline.item(atRow: outline.selectedRow) as? Item)?.node.path
        guard path != revealedPath || window?.firstResponder !== outline && path != nil && selected != path else { return }
        revealedPath = path
        guard let path, itemsByPath[path] != nil || expand else {
            needsReveal = path != nil
            outline.deselectAll(nil)
            return
        }
        if expand { expandAncestors(of: path) }
        guard let item = itemsByPath[path] else {
            needsReveal = true
            outline.deselectAll(nil)
            return
        }
        needsReveal = false
        let row = outline.row(forItem: item)
        guard row >= 0 else { return outline.deselectAll(nil) } // inside a collapsed folder
        outline.selectRowIndexes([row], byExtendingSelection: false)
        if scroll { outline.scrollRowToVisible(row) }
        onExpandedChange?()
    }

    /// Expanding a folder creates its rows, so a file inside an ignored folder is found too.
    private func expandAncestors(of path: String) {
        isRestoring = true
        for folder in FileTree.ancestors(of: path) {
            if let parent = itemsByPath[folder] {
                outline.expandItem(parent)
                expanded.insert(folder)
            }
        }
        isRestoring = false
    }

    func focus() { window?.makeFirstResponder(outline) }

    /// A file or folder (relative paths) was renamed or moved: folders open inside it stay open.
    func pathDidMove(from source: String, to destination: String) {
        let moved = Set(expanded.map { PathMove.moved($0, from: source, to: destination) ?? $0 })
        guard moved != expanded else { return }
        expanded = moved
        onExpandedChange?()
    }

    /// Edits the name of `path` (relative) in its row, like Cursor. The part before the
    /// extension starts selected; Return or clicking away renames, Escape cancels.
    /// Returns false when the row can't be shown (e.g. the sidebar is hidden).
    func beginRename(_ path: String) -> Bool {
        guard window != nil, !isHiddenOrHasHiddenAncestor, !scrollView.isHidden else { return false }
        expandAncestors(of: path)
        onExpandedChange?()
        guard let item = itemsByPath[path] else { return false }
        let row = outline.row(forItem: item)
        guard row >= 0 else { return false }
        outline.selectRowIndexes([row], byExtendingSelection: false)
        outline.scrollRowToVisible(row)
        guard let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? FileTreeCell else { return false }
        isRenaming = true
        // The keyboard goes back where it was (the tree, or the editor for F2 on a tab).
        let previous = window?.firstResponder
        cell.beginEditing(selectingStem: !item.node.isFolder) { [weak self] name in
            guard let self else { return false }
            isRenaming = false
            window?.makeFirstResponder(previous as? NSView ?? outline)
            let renamed = name.flatMap { onRename?(path, $0) }
            if let renamed { selectAfterReload = renamed }
            if let tree = pendingTree {
                pendingTree = nil
                show(tree)
            }
            return renamed != nil
        }
        return true
    }

    /// The selected row's relative path while the tree has the keyboard, so File menu
    /// commands (Reveal in Finder, Copy Path...) act on it instead of the active tab, like VS Code.
    var focusedPath: String? {
        guard window?.firstResponder === outline, let item = outline.item(atRow: outline.selectedRow) as? Item else { return nil }
        return item.node.path
    }

    // MARK: Actions

    @objc private func clicked() {
        guard let item = outline.item(atRow: outline.clickedRow) as? Item else { return }
        if item.node.isFolder {
            outline.isItemExpanded(item) ? outline.animator().collapseItem(item) : outline.animator().expandItem(item)
        } else {
            open(item, preview: true)
        }
    }

    @objc private func doubleClicked() {
        guard let item = outline.item(atRow: outline.clickedRow) as? Item, !item.node.isFolder else { return }
        open(item, preview: false)
    }

    private func openSelected(preview: Bool) {
        guard let item = outline.item(atRow: outline.selectedRow) as? Item else { return }
        if item.node.isFolder {
            outline.isItemExpanded(item) ? outline.collapseItem(item) : outline.expandItem(item)
        } else {
            open(item, preview: preview)
        }
    }

    private func open(_ item: Item, preview: Bool) {
        revealedPath = item.node.path
        onOpen?(item.node.path, preview)
    }

    // MARK: Right-click menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let item = outline.item(atRow: outline.clickedRow) as? Item
        let folder = item.map { $0.node.isFolder ? $0.node.path : ($0.node.path as NSString).deletingLastPathComponent } ?? ""
        menu.addItem(menuItem("New File...", .newFile(inFolder: folder)))
        menu.addItem(menuItem("New Folder...", .newFolder(inFolder: folder)))
        menu.addItem(.separator())
        let path = item?.node.path ?? ""
        menu.addItem(menuItem("Reveal in Finder", .revealInFinder(path)))
        menu.addItem(.separator())
        menu.addItem(menuItem("Copy Path", .copyPath(path)))
        menu.addItem(menuItem("Copy Relative Path", .copyRelativePath(path)))
        guard let item else { return }
        menu.addItem(.separator())
        menu.addItem(menuItem("Rename...", .rename(path)))
        menu.addItem(menuItem("Duplicate", .duplicate(path, isFolder: item.node.isFolder)))
        menu.addItem(menuItem("Move to Trash", .trash(path)))
    }

    private func menuItem(_ title: String, _ action: FileAction) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(performFileAction(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = action
        return item
    }

    @objc private func performFileAction(_ sender: NSMenuItem) {
        if let action = sender.representedObject as? FileAction { onFileAction?(action) }
    }

    // MARK: NSOutlineViewDataSource, NSOutlineViewDelegate

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        children(of: item as? Item).count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        children(of: item as? Item)[index]
    }

    /// A folder's rows, created the first time it's expanded.
    private func children(of item: Item?) -> [Item] {
        guard let item else { return roots }
        if let children = item.children { return children }
        let children = items(listed: item.node.children ?? [], in: item.node.path)
        item.children = children
        return children
    }

    /// Rows for a folder's listed files plus, read from disk, its ignored ones.
    private func items(listed: [FileNode], in folder: String) -> [Item] {
        let nodes = readFolder.map { FileTree.children(listed: listed, onDisk: $0(folder), folder: folder) } ?? listed
        return nodes.map { node in
            let item = Item(node)
            itemsByPath[node.path] = item
            return item
        }
    }

    // MARK: Drag and drop

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard let item = item as? Item else { return nil }
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString(item.node.path, forType: .flyderSidebarItem)
        pasteboardItem.setString(URL(fileURLWithPath: (folder as NSString).appendingPathComponent(item.node.path)).absoluteString, forType: .fileURL)
        return pasteboardItem
    }

    func outlineView(
        _ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int
    ) -> NSDragOperation {
        guard let path = draggedPath(info) else { return [] }
        // Onto a file or between rows: into the folder holding them, highlighted as a whole.
        let target = dropFolder(for: item as? Item, between: index != NSOutlineViewDropOnItemIndex)
        guard FileTree.moveDestination(of: path, into: target) != nil else { return [] }
        outlineView.setDropItem(target.isEmpty ? nil : itemsByPath[target], dropChildIndex: NSOutlineViewDropOnItemIndex)
        return .move
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        let folder = (item as? Item)?.node.path ?? ""
        guard let path = draggedPath(info), let destination = FileTree.moveDestination(of: path, into: folder),
              onMove?(path, folder) == true else { return false }
        // Like Cursor: the folder opens and the moved item is selected once the tree reloads.
        if !folder.isEmpty { expanded.insert(folder) }
        selectAfterReload = destination
        return true
    }

    private func draggedPath(_ info: NSDraggingInfo) -> String? {
        guard info.draggingSource as? NSOutlineView === outline else { return nil }
        return info.draggingPasteboard.string(forType: .flyderSidebarItem)
    }

    /// The folder a drop on `item` goes into: a folder itself, or a file's folder.
    /// `between`: the drop is between rows, and `item` is their parent.
    private func dropFolder(for item: Item?, between: Bool) -> String {
        guard let item else { return "" }
        if between || item.node.isFolder { return item.node.path }
        return (item.node.path as NSString).deletingLastPathComponent
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? Item)?.node.isFolder == true
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? Item else { return nil }
        let cell = outlineView.makeView(withIdentifier: FileTreeCell.identifier, owner: nil) as? FileTreeCell ?? FileTreeCell()
        cell.show(item.node, toolTip: DisplayPath.string(for: (folder as NSString).appendingPathComponent(item.node.path), folder: nil))
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let row = SelectionRowView()
        row.dimsWhenInactive = true
        return row
    }

    func outlineViewItemDidExpand(_ notification: Notification) { trackExpansion(notification, isExpanded: true) }
    func outlineViewItemDidCollapse(_ notification: Notification) { trackExpansion(notification, isExpanded: false) }

    private func trackExpansion(_ notification: Notification, isExpanded: Bool) {
        guard !isRestoring, let item = notification.userInfo?["NSObject"] as? Item else { return }
        if isExpanded { expanded.insert(item.node.path) } else { expanded.remove(item.node.path) }
        onExpandedChange?()
    }

    /// NSOutlineView needs reference-type items with stable identity.
    private final class Item: NSObject {
        let node: FileNode
        /// Nil until the folder is first expanded.
        var children: [Item]?

        init(_ node: FileNode) {
            self.node = node
        }
    }
}

extension NSPasteboard.PasteboardType {
    /// A row dragged inside the sidebar: its relative path.
    static let flyderSidebarItem = NSPasteboard.PasteboardType("com.goerwin.Flyder.sidebar-item")
}

@MainActor
private final class SidebarOutlineView: NSOutlineView {
    var onReturn: (() -> Void)?
    var onSpace: (() -> Void)?
    var onOpen: (() -> Void)?
    var onTrash: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        // Like Cursor: Return (36) and keypad Enter (76) rename, Space (49) previews,
        // Cmd+Down (125) opens for good. Cmd+Delete (51) trashes, like Finder.
        if event.keyCode == 36 || event.keyCode == 76 {
            onReturn?()
        } else if event.keyCode == 49, modifiers.isEmpty {
            onSpace?()
        } else if event.keyCode == 125, modifiers == .command {
            onOpen?()
        } else if event.keyCode == 51, event.modifierFlags.contains(.command) {
            onTrash?()
        } else if [123, 124].contains(event.keyCode), event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                  moveLikeVSCode(right: event.keyCode == 124) {
            // Handled: Left (123) / Right (124) moved to the parent / first child.
        } else if event.keyCode == 121 || event.keyCode == 116 {
            movePage(down: event.keyCode == 121)
        } else {
            super.keyDown(with: event)
        }
    }

    /// Page Down (121) / Page Up (116) move the selection by a page, like VS Code (macOS
    /// only scrolls).
    private func movePage(down: Bool) {
        guard numberOfRows > 0, let visible = enclosingScrollView?.contentView.bounds else { return }
        // A screenful of rows, less one so the old row stays in view.
        let rows = max(Int(visible.height / rowHeight) - 1, 1)
        let start = selectedRow >= 0 ? selectedRow : (down ? 0 : numberOfRows - 1)
        let row = min(max(start + (down ? rows : -rows), 0), numberOfRows - 1)
        selectRowIndexes([row], byExtendingSelection: false)
        scrollRowToVisible(row)
    }

    /// Like VS Code: Left on a file or collapsed folder selects its parent folder (a second
    /// Left collapses it); Right on an open folder selects its first child.
    /// Returns false to let the outline do its usual expand / collapse.
    private func moveLikeVSCode(right: Bool) -> Bool {
        guard selectedRow >= 0, let item = item(atRow: selectedRow) else { return false }
        let isOpenFolder = isExpandable(item) && isItemExpanded(item)
        let target: Any?
        if right {
            guard isOpenFolder, numberOfChildren(ofItem: item) > 0 else { return false }
            target = child(0, ofItem: item)
        } else {
            guard !isOpenFolder, let parent = parent(forItem: item) else { return false }
            target = parent
        }
        let row = self.row(forItem: target)
        guard row >= 0 else { return false }
        selectRowIndexes([row], byExtendingSelection: false)
        scrollRowToVisible(row)
        return true
    }
}

/// One row: an icon and the name.
@MainActor
private final class FileTreeCell: NSTableCellView, NSTextFieldDelegate {
    static let identifier = NSUserInterfaceItemIdentifier("FileTreeCell")
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        // Not assigned to `textField`/`imageView`: AppKit would restyle them (bolder,
        // white) in selected rows, and selection must only change the background.
        label.textColor = .labelColor
        icon.symbolConfiguration = .init(pointSize: Zoom.text(12), weight: .regular)
        label.font = .systemFont(ofSize: Zoom.text(13))
        label.lineBreakMode = .byTruncatingMiddle
        for view in [icon, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(2)),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: Zoom.size(16)),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: Zoom.size(6)),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Zoom.size(-4)),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Gets the typed name (nil: cancelled) and returns whether it was used.
    private var editDone: ((String?) -> Bool)?
    private var nameBeforeEditing = ""

    /// Turns the name into a text field, same font and place, so nothing moves.
    func beginEditing(selectingStem: Bool, done: @escaping (String?) -> Bool) {
        editDone = done
        nameBeforeEditing = label.stringValue
        label.isEditable = true
        label.drawsBackground = true
        label.backgroundColor = .textBackgroundColor
        label.delegate = self
        window?.makeFirstResponder(label)
        // The field editor adds 2pt before the text; without it the name doesn't move.
        (label.currentEditor() as? NSTextView)?.textContainer?.lineFragmentPadding = 0
        let name = label.stringValue as NSString
        let length = selectingStem ? (name.deletingPathExtension as NSString).length : name.length
        label.currentEditor()?.selectedRange = NSRange(location: 0, length: length)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)): finishEditing(nil)
        case #selector(NSResponder.insertNewline(_:)): finishEditing(label.stringValue)
        default: return false
        }
        return true
    }

    /// Clicking away renames, like VS Code.
    func controlTextDidEndEditing(_ notification: Notification) { finishEditing(label.stringValue) }

    private func finishEditing(_ name: String?) {
        guard let done = editDone else { return }
        editDone = nil
        label.isEditable = false
        label.drawsBackground = false
        label.delegate = nil
        let typed = label.stringValue
        label.stringValue = nameBeforeEditing
        if done(name) { label.stringValue = typed }
    }

    /// - Parameter toolTip: the full path, shown on hover (the name may be cut off), like tabs.
    func show(_ node: FileNode, toolTip: String) {
        label.stringValue = node.name
        // On the row and its text, so it shows anywhere on the row.
        self.toolTip = toolTip
        label.toolTip = toolTip
        // Ignored files stay visible, muted, like VS Code (F29).
        label.textColor = node.isIgnored ? Colors.secondaryText : .labelColor
        // Accessibility help replaces the tooltip's, so it holds both.
        label.setAccessibilityHelp(node.isIgnored ? "\(toolTip) (ignored)" : toolTip)
        icon.image = NSImage(systemSymbolName: node.isFolder ? "folder" : "doc.text", accessibilityDescription: nil)
        icon.contentTintColor = node.isFolder ? Colors.folderIcon : Colors.fileIcon
    }
}

/// A clip view that never scrolls above `hiddenTop`, so empty space at the top of the
/// list stays out of view.
private final class TopTrimmedClipView: NSClipView {
    var hiddenTop: CGFloat = 0 {
        didSet {
            guard hiddenTop != oldValue else { return }
            scroll(to: constrainBoundsRect(bounds).origin)
            enclosingScrollView?.reflectScrolledClipView(self)
        }
    }

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        // The list is flipped: y grows downward.
        rect.origin.y = max(rect.origin.y, hiddenTop)
        return rect
    }
}
