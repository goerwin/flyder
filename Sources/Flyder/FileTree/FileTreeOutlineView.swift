import AppKit

/// The tree's keyboard, like Cursor and VS Code.
@MainActor
final class FileTreeOutlineView: NSOutlineView {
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
        } else if event.keyCode == 124, modifiers.isEmpty, selectFirstChild() {
            // Handled: Right (124) on an open folder. (macOS's own Left already selects the
            // parent of a file or closed folder, like VS Code.)
        } else if event.keyCode == 121 || event.keyCode == 116 {
            movePage(down: event.keyCode == 121)
        } else {
            super.keyDown(with: event)
        }
    }

    /// Every click on a folder opens or closes it, even fast ones macOS counts as double
    /// or triple clicks (the table sends its click action only for the first).
    override func mouseDown(with event: NSEvent) {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        guard event.clickCount > 1, row >= 0, let item = item(atRow: row), isExpandable(item) else {
            return super.mouseDown(with: event)
        }
        isItemExpanded(item) ? animator().collapseItem(item) : animator().expandItem(item)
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

    /// Like VS Code: Right on an open folder selects its first child.
    /// Returns false to let the outline do its usual expand.
    private func selectFirstChild() -> Bool {
        guard selectedRow >= 0, let item = item(atRow: selectedRow), isExpandable(item), isItemExpanded(item),
              numberOfChildren(ofItem: item) > 0 else { return false }
        let row = self.row(forItem: child(0, ofItem: item))
        guard row >= 0 else { return false }
        selectRowIndexes([row], byExtendingSelection: false)
        scrollRowToVisible(row)
        return true
    }
}
