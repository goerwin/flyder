import AppKit
import FlyderCore

/// The editor's text view. File drags go to the window (which opens them as tabs)
/// instead of inserting the file's path as text. Text drags work as usual.
@MainActor
final class EditorTextView: NSTextView {
    /// macOS doesn't check the menu for Option or Control shortcuts without Command
    /// (like Option+K) before typing them ("˚") or running text commands (Ctrl+K deletes
    /// to the line end), so offer them to the menu first. Shortcuts can be changed (F32).
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if !modifiers.isDisjoint(with: [.option, .control]), !modifiers.contains(.command),
           NSApp.mainMenu?.performKeyEquivalent(with: event) == true {
            return
        }
        super.keyDown(with: event)
    }

    // MARK: Move line (F20)

    @objc func moveLineUp(_ sender: Any?) { moveLines(.up) }
    @objc func moveLineDown(_ sender: Any?) { moveLines(.down) }

    private func moveLines(_ direction: LineMove.Direction) {
        guard isEditable, let edit = LineMove.edit(moving: direction, selection: selectedRange(), in: string) else { return }
        // One undo step that restores the old selection.
        breakUndoCoalescing()
        guard shouldChangeText(in: edit.range, replacementString: edit.text) else { return }
        textStorage?.replaceCharacters(in: edit.range, with: NSAttributedString(string: edit.text, attributes: typingAttributes))
        didChangeText()
        setSelectedRange(edit.selection)
        scrollRangeToVisible(edit.selection)
    }

    // MARK: File drags

    /// The nearest enclosing view that accepts file drops.
    private var fileDropTarget: NSDraggingDestination? {
        var view = superview
        while let current = view, !current.registeredDraggedTypes.contains(.fileURL) { view = current.superview }
        return view
    }

    private func isFileDrag(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isFileDrag(sender) ? fileDropTarget?.draggingEntered?(sender) ?? [] : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        isFileDrag(sender) ? fileDropTarget?.draggingEntered?(sender) ?? [] : super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isFileDrag(sender) || super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isFileDrag(sender) ? fileDropTarget?.performDragOperation?(sender) ?? false : super.performDragOperation(sender)
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        if let sender, isFileDrag(sender) { return }
        super.concludeDragOperation(sender)
    }
}
