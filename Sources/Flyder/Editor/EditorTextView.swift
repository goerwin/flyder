import AppKit

/// The editor's text view. File drags go to the window (which opens them as tabs)
/// instead of inserting the file's path as text. Text drags work as usual.
@MainActor
final class EditorTextView: NSTextView {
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
