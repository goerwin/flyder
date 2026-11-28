import AppKit
import FlyderCore

/// The editor's text view. File drags go to the window (which opens them as tabs)
/// instead of inserting the file's path as text. Text drags work as usual.
/// Don't override `draw(_:)`: AppKit then silently switches the view to TextKit 1.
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

    // MARK: Line numbers (F24)

    /// Where each line starts, kept up to date on every edit.
    private(set) var lineIndex = LineIndex("")
    var showsLineNumbers = false {
        didSet { updateGutter() }
    }
    var lineNumberFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular) {
        didSet { updateGutter() }
    }
    /// Called when the space the numbers need changes (e.g. from 99 to 100 lines).
    var onGutterWidthChange: (() -> Void)?
    /// Room the numbers need left of the text, including the gap. 0 when hidden.
    private(set) var gutterWidth: CGFloat = 0
    private lazy var gutter = LineNumberGutter(textView: self)

    /// Starts following edits to keep `lineIndex` current.
    func trackLines() {
        guard let storage = textStorage else { return }
        lineIndex = LineIndex(storage.mutableString)
        addSubview(gutter)
        NotificationCenter.default.addObserver(
            self, selector: #selector(storageDidProcessEditing(_:)),
            name: NSTextStorage.didProcessEditingNotification, object: storage
        )
    }

    @objc private func storageDidProcessEditing(_ notification: Notification) {
        guard let storage = notification.object as? NSTextStorage, storage.editedMask.contains(.editedCharacters) else { return }
        let lineCount = lineIndex.lineCount
        // `mutableString`, not `string`: bridging `string` copies the whole text.
        lineIndex.update(editedRange: storage.editedRange, changeInLength: storage.changeInLength, in: storage.mutableString)
        if lineIndex.lineCount != lineCount { updateGutter() }
        redrawLineNumbers()
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        // The current line's number is brighter.
        redrawLineNumbers()
    }

    private func updateGutter() {
        let digits = max(String(lineIndex.lineCount).count, 2)
        let digitWidth = ("0" as NSString).size(withAttributes: [.font: lineNumberFont]).width
        let width = showsLineNumbers ? (CGFloat(digits) * digitWidth + Self.gutterGap).rounded(.up) : 0
        gutter.isHidden = !showsLineNumbers
        guard width != gutterWidth else { return redrawLineNumbers() }
        gutterWidth = width
        onGutterWidthChange?()
        gutter.needsDisplay = true
    }

    /// Sizes the numbers' view to the space left of the text. Call after changing the inset.
    func layoutGutter() {
        gutter.frame = NSRect(x: 0, y: 0, width: textContainerOrigin.x, height: bounds.height)
    }

    private static let gutterGap: CGFloat = 20

    private func redrawLineNumbers() {
        guard showsLineNumbers else { return }
        gutter.setNeedsDisplay(visibleRect)
    }

    /// Draws the numbers of the laid-out lines in `rect`, right-aligned just left of the text.
    fileprivate func drawLineNumbers(in rect: NSRect) {
        guard let layout = textLayoutManager, let content = layout.textContentManager else { return }
        let origin = textContainerOrigin
        let documentStart = layout.documentRange.location
        let currentLine = lineIndex.line(at: selectedRange().location)
        let ascender = lineNumberFont.ascender

        func draw(_ line: Int, baseline: CGFloat) {
            let color: NSColor = line == currentLine ? .secondaryLabelColor : .tertiaryLabelColor
            let number = NSAttributedString(string: String(line), attributes: [.font: lineNumberFont, .foregroundColor: color])
            let x = origin.x - Self.gutterGap - number.size().width
            number.draw(at: NSPoint(x: x, y: origin.y + baseline - ascender))
        }

        // Starts at the line at the top of `rect`; only laid-out (visible) lines are drawn.
        let top = layout.textLayoutFragment(for: CGPoint(x: 0, y: max(rect.minY - origin.y, 0)))
        layout.enumerateTextLayoutFragments(from: top?.rangeInElement.location ?? documentStart) { fragment in
            let frame = fragment.layoutFragmentFrame
            if frame.minY + origin.y > rect.maxY { return false }
            guard frame.maxY + origin.y >= rect.minY, let first = fragment.textLineFragments.first else { return true }
            let line = lineIndex.line(at: content.offset(from: documentStart, to: fragment.rangeInElement.location))
            draw(line, baseline: frame.minY + first.typographicBounds.minY + first.glyphOrigin.y)
            // After a final newline, the empty last line is an extra line in the last fragment.
            if let last = fragment.textLineFragments.last, fragment.textLineFragments.count > 1,
               last.characterRange.length == 0, line + 1 == lineIndex.lineCount {
                draw(line + 1, baseline: frame.minY + last.typographicBounds.minY + last.glyphOrigin.y)
            }
            return true
        }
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

/// The strip left of the text that shows line numbers. A subview of the text view
/// (same coordinates), so it scrolls with the text. Clicks pass through to the text.
@MainActor
private final class LineNumberGutter: NSView {
    private unowned let textView: EditorTextView

    init(textView: EditorTextView) {
        self.textView = textView
        super.init(frame: .zero)
        autoresizingMask = [.height]
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        textView.drawLineNumbers(in: dirtyRect)
    }
}
