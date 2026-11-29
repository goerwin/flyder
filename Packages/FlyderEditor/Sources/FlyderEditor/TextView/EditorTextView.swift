import AppKit

/// The editor's text view. File drags go to the window (which opens them as tabs)
/// instead of inserting the file's path as text. Text drags work as usual.
/// Don't override `draw(_:)`: AppKit then silently switches the view to TextKit 1.
@MainActor
final class EditorTextView: NSTextView, EditorActions {
    var theme = EditorTheme()

    /// Page Down / Page Up move the caret by a page and scroll with it, so the caret keeps
    /// its place on screen, like VS Code. (macOS only scrolls, and its own `pageDown(_:)`
    /// moves a single line with TextKit 2.)
    override func scrollPageDown(_ sender: Any?) { movePage(down: true, select: false) }
    override func scrollPageUp(_ sender: Any?) { movePage(down: false, select: false) }
    override func pageDown(_ sender: Any?) { movePage(down: true, select: false) }
    override func pageUp(_ sender: Any?) { movePage(down: false, select: false) }
    override func pageDownAndModifySelection(_ sender: Any?) { movePage(down: true, select: true) }
    override func pageUpAndModifySelection(_ sender: Any?) { movePage(down: false, select: true) }

    private func movePage(down: Bool, select: Bool) {
        guard let clipView = enclosingScrollView?.contentView,
              let lineHeight = defaultParagraphStyle?.minimumLineHeight, lineHeight > 0 else { return }
        // A screenful of lines, less one so the last line stays in view.
        let lines = max(Int(clipView.bounds.height / lineHeight) - 1, 1)
        let origin = scrollDestination
        withoutScrolling {
            for _ in 0..<lines {
                switch (down, select) {
                case (true, false): moveDown(nil)
                case (false, false): moveUp(nil)
                case (true, true): moveDownAndModifySelection(nil)
                case (false, true): moveUpAndModifySelection(nil)
                }
            }
        }
        let maxY = max(frame.height - clipView.bounds.height, 0)
        let y = min(max(origin.y + CGFloat(down ? lines : -lines) * lineHeight, 0), maxY)
        scrollSmoothly(to: NSPoint(x: origin.x, y: y))
    }

    // MARK: Smooth keyboard scrolling, like VS Code

    /// Lines kept in view past the caret when the keyboard moves it.
    private static let caretMargin: CGFloat = 5

    private struct ScrollAnimation {
        var from: NSPoint, to: NSPoint, start: CFTimeInterval
        /// Where the last frame left the view: anything else means something else scrolled it.
        var current: NSPoint
    }
    private var scrollAnimation: ScrollAnimation?
    private var scrollLink: CADisplayLink?
    private var isScrollingSmoothly = false

    /// Where the view is, or where an ongoing smooth scroll is headed.
    private var scrollDestination: NSPoint {
        scrollAnimation?.to ?? enclosingScrollView?.contentView.bounds.origin ?? .zero
    }

    /// Runs `command` and undoes any scrolling AppKit does in it (it jumps to the caret).
    private func withoutScrolling(_ command: () -> Void) {
        guard let clipView = enclosingScrollView?.contentView else { return command() }
        let origin = clipView.bounds.origin
        command()
        if clipView.bounds.origin != origin { clipView.scroll(to: origin) }
    }

    /// Runs a keyboard command, then scrolls smoothly to show the caret (the end of the
    /// selection that moved) with `caretMargin` lines around it, like VS Code.
    private func scrollingSmoothly(_ command: () -> Void) {
        guard !isScrollingSmoothly, let clipView = enclosingScrollView?.contentView else { return command() }
        isScrollingSmoothly = true
        defer { isScrollingSmoothly = false }
        let before = selectedRange(), origin = clipView.bounds.origin
        command()
        let after = selectedRange(), jumped = clipView.bounds.origin
        if jumped != origin { clipView.scroll(to: origin) }
        guard after != before || jumped != origin,
              let lineHeight = defaultParagraphStyle?.minimumLineHeight,
              let caret = caretRect(at: after.location != before.location ? after.location : NSMaxRange(after)) else { return }
        let y = CaretScroll.target(
            caret: caret.minY...caret.maxY, top: scrollDestination.y, height: clipView.bounds.height,
            contentHeight: frame.height, margin: Self.caretMargin * lineHeight
        )
        // Sideways, AppKit's own reveal (for unwrapped lines) is kept.
        scrollSmoothly(to: NSPoint(x: jumped.x, y: y))
    }

    /// The caret's line rectangle at `offset`, in view coordinates.
    private func caretRect(at offset: Int) -> NSRect? {
        guard let layout = textLayoutManager, let content = layout.textContentManager,
              let location = content.location(content.documentRange.location, offsetBy: offset) else { return nil }
        var rect: NSRect?
        layout.enumerateTextSegments(in: NSTextRange(location: location), type: .standard, options: [.rangeNotRequired]) { _, frame, _, _ in
            rect = frame
            return false
        }
        let origin = textContainerOrigin
        return rect.map { $0.offsetBy(dx: origin.x, dy: origin.y) }
    }

    private func scrollSmoothly(to target: NSPoint) {
        guard let clipView = enclosingScrollView?.contentView else { return }
        let origin = clipView.bounds.origin
        guard target != scrollDestination || scrollAnimation == nil && target != origin else { return }
        scrollAnimation = ScrollAnimation(from: origin, to: target, start: CACurrentMediaTime(), current: origin)
        if scrollLink == nil {
            let link = displayLink(target: self, selector: #selector(stepScrollAnimation(_:)))
            link.add(to: .main, forMode: .common)
            scrollLink = link
        }
    }

    @objc private func stepScrollAnimation(_ link: CADisplayLink) {
        guard let clipView = enclosingScrollView?.contentView, var animation = scrollAnimation,
              clipView.bounds.origin == animation.current else { return stopScrollAnimation() }
        let progress = (link.targetTimestamp - animation.start) / CaretScroll.duration
        let size = clipView.bounds.size
        let point = NSPoint(
            x: CaretScroll.position(from: animation.from.x, to: animation.to.x, viewport: size.width, progress: progress),
            y: CaretScroll.position(from: animation.from.y, to: animation.to.y, viewport: size.height, progress: progress)
        )
        clipView.scroll(to: point)
        enclosingScrollView?.reflectScrolledClipView(clipView)
        animation.current = clipView.bounds.origin
        scrollAnimation = animation
        if progress >= 1 { stopScrollAnimation() }
    }

    private func stopScrollAnimation() {
        scrollLink?.invalidate()
        scrollLink = nil
        scrollAnimation = nil
    }

    /// macOS doesn't check the menu for Option or Control shortcuts without Command
    /// (like Option+K) before typing them ("˚") or running text commands (Ctrl+K deletes
    /// to the line end), so offer them to the menu first. Shortcuts can be changed (F32).
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if !modifiers.isDisjoint(with: [.option, .control]), !modifiers.contains(.command),
           NSApp.mainMenu?.performKeyEquivalent(with: event) == true {
            return
        }
        // Home / End move to the line start / end, like VS Code (macOS only scrolls).
        if modifiers.subtracting(.shift).isEmpty, event.keyCode == 115 || event.keyCode == 119 {
            let extend = modifiers.contains(.shift)
            scrollingSmoothly {
                if event.keyCode == 115 {
                    extend ? moveToBeginningOfLineAndModifySelection(nil) : moveToBeginningOfLine(nil)
                } else {
                    extend ? moveToEndOfLineAndModifySelection(nil) : moveToEndOfLine(nil)
                }
            }
            return
        }
        super.keyDown(with: event)
    }

    // MARK: Word moves (Option+Left/Right), like VS Code

    /// The moving end of the selection, remembered for the selection it belongs to.
    /// AppKit doesn't expose it, so it's learned from keyboard selection changes.
    private var selectionHead: (offset: Int, range: NSRange)?

    override func doCommand(by selector: Selector) {
        scrollingSmoothly { run(selector) }
    }

    private func run(_ selector: Selector) {
        switch selector {
        case #selector(moveWordLeft(_:)), #selector(moveWordBackward(_:)): moveByWord(left: true, extend: false)
        case #selector(moveWordRight(_:)), #selector(moveWordForward(_:)): moveByWord(left: false, extend: false)
        case #selector(moveWordLeftAndModifySelection(_:)), #selector(moveWordBackwardAndModifySelection(_:)):
            moveByWord(left: true, extend: true)
        case #selector(moveWordRightAndModifySelection(_:)), #selector(moveWordForwardAndModifySelection(_:)):
            moveByWord(left: false, extend: true)
        case #selector(deleteWordBackward(_:)): deleteByWord(left: true)
        case #selector(deleteWordForward(_:)): deleteByWord(left: false)
        // Tab indents when the selection spans lines, and inserts one indentation level otherwise.
        case #selector(insertTab(_:)) where (selectedText as NSString).contains("\n"): indentLines(nil)
        case #selector(insertTab(_:)): insertText(indentUnit, replacementRange: selectedRange())
        case #selector(insertBacktab(_:)): outdentLines(nil)
        case #selector(insertNewline(_:)):
            if let text = textStorage?.mutableString { apply(Newline.edit(selectedRange(), in: text, markdown: isMarkdown), asUndoStep: false) }
        default:
            let before = selectedRange()
            super.doCommand(by: selector)
            let after = selectedRange()
            if NSStringFromSelector(selector).hasSuffix("AndModifySelection:") {
                // Whichever end moved is the head.
                selectionHead = (after.location != before.location ? after.location : NSMaxRange(after), after)
            }
        }
    }

    private var selectedText: String { (string as NSString).substring(with: selectedRange()) }

    private func head(movingLeft: Bool) -> Int {
        let range = selectedRange()
        if let selectionHead, selectionHead.range == range { return selectionHead.offset }
        // Unknown (e.g. a mouse selection): assume the end in the direction of travel.
        return movingLeft ? range.location : NSMaxRange(range)
    }

    private func moveByWord(left: Bool, extend: Bool) {
        guard let text = textStorage?.mutableString else { return }
        let range = selectedRange()
        let head = head(movingLeft: left)
        let target = left ? WordMove.left(from: head, in: text) : WordMove.right(from: head, in: text)
        if extend {
            let anchor = range.length == 0 ? range.location : (head == range.location ? NSMaxRange(range) : range.location)
            let selection = NSRange(location: min(anchor, target), length: abs(target - anchor))
            setSelectedRange(selection)
            selectionHead = (target, selection)
        } else {
            setSelectedRange(NSRange(location: target, length: 0))
        }
    }

    private func deleteByWord(left: Bool) {
        guard let text = textStorage?.mutableString else { return }
        let range = selectedRange()
        guard range.length == 0 else { return left ? deleteBackward(nil) : deleteForward(nil) }
        let target = left ? WordMove.left(from: range.location, in: text) : WordMove.right(from: range.location, in: text)
        let deleted = NSRange(location: min(target, range.location), length: abs(target - range.location))
        guard deleted.length > 0 else { return }
        // Each word delete is its own undo step.
        breakUndoCoalescing()
        guard shouldChangeText(in: deleted, replacementString: "") else { return }
        textStorage?.replaceCharacters(in: deleted, with: "")
        didChangeText()
        setSelectedRange(NSRange(location: deleted.location, length: 0))
    }

    /// Multiplies the editor's spacing (`EditorSettings.scale`).
    var scale: CGFloat = 1 {
        didSet {
            guard scale != oldValue else { return }
            updateGutter()
            textLayoutManager.map { $0.invalidateLayout(for: $0.documentRange) }  // the block bands
        }
    }

    /// Space between the editor's edges and the text, the same on all four sides.
    var edgeInset: CGFloat { (16 * scale).rounded() }
    /// Between the line numbers and the text.
    private var gutterGap: CGFloat { 20 * scale }

    /// The left inset holds the line numbers (when shown), so the text starts after them.
    override var textContainerOrigin: NSPoint {
        NSPoint(x: edgeInset + gutterWidth, y: textContainerInset.height)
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
    /// How far each line's text is drawn above where TextKit places it: TextKit puts a line's
    /// extra height above the text, and this moves the text to the middle of its line.
    var textLift: CGFloat = 0 {
        didSet {
            guard textLift != oldValue, let layout = textLayoutManager else { return }
            layout.delegate = self
            layout.invalidateLayout(for: layout.documentRange)
        }
    }
    /// Called when the space the numbers need changes (e.g. from 99 to 100 lines).
    var onGutterWidthChange: (() -> Void)?
    /// Room the numbers need left of the text, including the gap. 0 when hidden.
    private(set) var gutterWidth: CGFloat = 0
    private lazy var gutter = LineNumberGutter(textView: self)
    private lazy var selectionView = SelectionView(textView: self)

    /// Starts following edits to keep `lineIndex` current.
    func trackLines() {
        guard let storage = textStorage else { return }
        lineIndex = LineIndex(storage.mutableString)
        addSubview(gutter)
        addSubview(caretView)
        selectionView.frame = bounds
        addSubview(selectionView, positioned: .below, relativeTo: nil)
        if let clipView = enclosingScrollView?.contentView {
            clipView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(clipViewDidScroll(_:)), name: NSView.boundsDidChangeNotification, object: clipView
            )
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(storageDidProcessEditing(_:)),
            name: NSTextStorage.didProcessEditingNotification, object: storage
        )
    }

    @objc private func storageDidProcessEditing(_ notification: Notification) {
        guard let storage = notification.object as? NSTextStorage, storage.editedMask.contains(.editedCharacters) else { return }
        textEdits += 1
        let lineCount = lineIndex.lineCount
        // `mutableString`, not `string`: bridging `string` copies the whole text.
        lineIndex.update(editedRange: storage.editedRange, changeInLength: storage.changeInLength, in: storage.mutableString)
        if lineIndex.lineCount != lineCount { updateGutter() }
        redrawLineNumbers()
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        selectionView.setNeedsDisplay(visibleRect)
        updateCaret()
        if !stillSelecting { recordSelectionChange() }
        // The current line's number is brighter.
        redrawLineNumbers()
    }

    /// Draws the selection in `rect`, like VS Code: behind the selected characters only (so
    /// spaces at a line's end show), the full height of each line (no gaps between lines),
    /// and one space wide for a selected line break (so empty lines show too). AppKit's own
    /// selection is clear (`selectedTextAttributes`). Only laid-out (visible) lines are drawn.
    fileprivate func drawSelection(in rect: NSRect) {
        let ranges = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        guard !ranges.isEmpty, let layout = textLayoutManager, let content = layout.textContentManager,
              let text = textStorage?.mutableString else { return }
        let origin = textContainerOrigin
        let documentStart = layout.documentRange.location
        let breakWidth = (" " as NSString).size(withAttributes: [.font: font ?? NSFont.systemFont(ofSize: 13)]).width
        theme.selection.setFill()

        // Lines AppKit asks for ahead of scrolling may not be laid out yet.
        layout.ensureLayout(for: rect.offsetBy(dx: -origin.x, dy: -origin.y))
        let top = layout.textLayoutFragment(for: CGPoint(x: 0, y: max(rect.minY - origin.y, 0)))
        layout.enumerateTextLayoutFragments(from: top?.rangeInElement.location ?? documentStart) { fragment in
            let frame = fragment.layoutFragmentFrame
            if frame.minY + origin.y > rect.maxY { return false }
            guard frame.maxY + origin.y >= rect.minY else { return true }
            let fragmentStart = content.offset(from: documentStart, to: fragment.rangeInElement.location)
            for line in fragment.textLineFragments where line.characterRange.length > 0 {
                let start = fragmentStart + line.characterRange.location
                var end = start + line.characterRange.length
                let endsWithBreak = text.character(at: end - 1) == 10
                if endsWithBreak { end -= 1 }
                for range in ranges {
                    let from = max(range.location, start), to = min(NSMaxRange(range), end)
                    let selectsBreak = endsWithBreak && range.location <= end && NSMaxRange(range) > end
                    guard from < to || selectsBreak else { continue }
                    let bounds = line.typographicBounds
                    let minX = line.locationForCharacter(at: from - fragmentStart).x
                    let maxX = line.locationForCharacter(at: max(from, to) - fragmentStart).x + (selectsBreak ? breakWidth : 0)
                    NSRect(
                        x: origin.x + frame.minX + bounds.minX + minX, y: origin.y + frame.minY + bounds.minY,
                        width: maxX - minX, height: bounds.height
                    ).fill()
                }
            }
            return true
        }
    }

    private func updateGutter() {
        let digits = max(String(lineIndex.lineCount).count, 2)
        let digitWidth = ("0" as NSString).size(withAttributes: [.font: lineNumberFont]).width
        let width = showsLineNumbers ? (CGFloat(digits) * digitWidth + gutterGap).rounded(.up) : 0
        gutter.isHidden = !showsLineNumbers
        guard width != gutterWidth else { return redrawLineNumbers() }
        gutterWidth = width
        onGutterWidthChange?()
        gutter.needsDisplay = true
    }

    /// Sizes the numbers' view to the space left of the text. Call after changing the inset.
    func layoutGutter() {
        gutter.frame = NSRect(x: 0, y: 0, width: textContainerOrigin.x, height: bounds.height)
        selectionView.needsDisplay = true
        updateCaret()
    }

    // MARK: Cursor Undo / Redo (Cmd+U, Cmd+Shift+U), like VS Code

    private var selectionHistory = SelectionHistory()
    /// Edits to the text so far, to tell selection changes made by edits from moves.
    private var textEdits = 0
    /// The selection after the last finished change (a mouse drag finishes on release), and `textEdits` then.
    private var settledSelection: (range: NSRange, edits: Int)?
    private var isRestoringSelection = false

    private func recordSelectionChange() {
        let range = selectedRange()
        if let settled = settledSelection, settled.edits == textEdits, settled.range != range, !isRestoringSelection {
            selectionHistory.record(settled.range)
        }
        settledSelection = (range, textEdits)
    }

    @objc func cursorUndo(_ sender: Any?) { restoreSelection(selectionHistory.undo(from: selectedRange())) }
    @objc func cursorRedo(_ sender: Any?) { restoreSelection(selectionHistory.redo(from: selectedRange())) }

    private func restoreSelection(_ range: NSRange?) {
        guard let range else { return }
        // Edits since may have shortened the text.
        let length = textStorage?.length ?? 0
        let location = min(range.location, length)
        isRestoringSelection = true
        defer { isRestoringSelection = false }
        scrollingSmoothly { setSelectedRange(NSRange(location: location, length: min(range.length, length - location))) }
    }

    // MARK: Caret

    /// AppKit's caret has no width setting, so it's clear and this one is drawn instead.
    var caretColor: NSColor = .controlAccentColor {
        didSet { caretView.color = caretColor }
    }
    var caretWidth: CGFloat = 2 {
        didSet { updateCaret() }
    }
    private lazy var caretView = CaretView()

    /// Shows the caret at an empty selection while the editor has the keyboard, the full
    /// height of its line like VS Code, and restarts its blink.
    private func updateCaret() {
        let selection = selectedRange()
        guard selection.length == 0, isEditable, window?.isKeyWindow == true, window?.firstResponder === self,
              let line = caretRect(at: selection.location) else {
            caretView.isHidden = true
            return
        }
        let scale = window?.backingScaleFactor ?? 2
        let x = ((line.minX - caretWidth / 2) * scale).rounded() / scale
        let frame = NSRect(x: x, y: line.minY, width: caretWidth, height: line.height)
        guard frame != caretView.frame || caretView.isHidden else { return }
        caretView.frame = frame
        caretView.isHidden = false
        caretView.restartBlink()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateCaret()  // rewrapping moves it
        redrawBesideText()
    }

    override func becomeFirstResponder() -> Bool {
        defer { updateCaret() }
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        defer { updateCaret() }
        return super.resignFirstResponder()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        guard let window else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowKeyDidChange(_:)), name: name, object: window)
        }
        updateCaret()
    }

    @objc private func windowKeyDidChange(_ notification: Notification) { updateCaret() }

    private func redrawLineNumbers() {
        guard showsLineNumbers else { return }
        gutter.setNeedsDisplay(visibleRect)
    }

    /// The selection and line numbers are drawn apart from the text, so they're redrawn
    /// whenever lines may have moved: when the view scrolls or resizes, and when TextKit lays
    /// lines out again (a wrapped line gets its real height only then, moving the lines below).
    /// Otherwise they lag a frame or more behind the text while scrolling.
    /// The selection is redrawn even when there's none: one drawn before may still be there in
    /// the parts that scroll into view (a selection change redraws only what showed then).
    fileprivate func redrawBesideText() {
        selectionView.setNeedsDisplay(visibleRect)
        redrawLineNumbers()
    }

    @objc private func clipViewDidScroll(_ notification: Notification) { redrawBesideText() }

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
            let x = origin.x - gutterGap - number.size().width
            number.draw(at: NSPoint(x: x, y: origin.y + baseline - textLift - ascender))
        }

        // Starts at the line at the top of `rect`; only laid-out (visible) lines are drawn.
        // Lines AppKit asks for ahead of scrolling may not be laid out yet.
        layout.ensureLayout(for: rect.offsetBy(dx: -origin.x, dy: -origin.y))
        let top = layout.textLayoutFragment(for: CGPoint(x: 0, y: max(rect.minY - origin.y, 0)))
        layout.enumerateTextLayoutFragments(from: top?.rangeInElement.location ?? documentStart) { fragment in
            let frame = fragment.layoutFragmentFrame
            if frame.minY + origin.y > rect.maxY { return false }
            guard frame.maxY + origin.y >= rect.minY, let first = fragment.textLineFragments.first else { return true }
            let line = lineIndex.line(at: content.offset(from: documentStart, to: fragment.rangeInElement.location))
            draw(line, baseline: frame.minY + first.typographicBounds.minY + first.glyphOrigin.y)
            // After a final newline, the empty last line is an extra line in the last fragment.
            // Its own reported position is a line too low, so it's placed right under the line above.
            let lines = fragment.textLineFragments
            if lines.count > 1, let last = lines.last, last.characterRange.length == 0, line + 1 == lineIndex.lineCount {
                let above = lines[lines.count - 2]
                draw(line + 1, baseline: frame.minY + above.typographicBounds.maxY + above.glyphOrigin.y)
            }
            return true
        }
    }

    // MARK: Move line (F20)

    @objc func moveLineUp(_ sender: Any?) { moveLines(.up) }
    @objc func moveLineDown(_ sender: Any?) { moveLines(.down) }

    private func moveLines(_ direction: LineMove.Direction) {
        apply(LineMove.edit(moving: direction, selection: selectedRange(), in: string))
    }

    // MARK: Line commands (F35)

    /// Spaces per indentation level when the file has no indentation yet (config and file type).
    var tabWidth = 4
    /// Enter continues Markdown lists.
    var isMarkdown = false

    /// Detected on each use from the start of the text, so it follows edits and costs little.
    private var indentation: Indentation {
        LineEdits.indentation(in: textStorage?.mutableString ?? NSString(), defaultSize: tabWidth)
    }
    private var indentUnit: String { indentation.unit }

    @objc func indentLines(_ sender: Any?) { apply(LineEdits.indent(selectedRange(), in: string, unit: indentUnit)) }
    @objc func outdentLines(_ sender: Any?) {
        apply(LineEdits.outdent(selectedRange(), in: string, tabWidth: indentation.size))
    }
    @objc func deleteLine(_ sender: Any?) { apply(LineEdits.delete(selectedRange(), in: string)) }
    @objc func copyLineUp(_ sender: Any?) { apply(LineEdits.copy(selectedRange(), in: string, down: false)) }
    @objc func copyLineDown(_ sender: Any?) { apply(LineEdits.copy(selectedRange(), in: string, down: true)) }
    @objc func insertLineBelow(_ sender: Any?) { apply(LineEdits.insertLine(selectedRange(), in: string, below: true)) }
    @objc func insertLineAbove(_ sender: Any?) { apply(LineEdits.insertLine(selectedRange(), in: string, below: false)) }

    /// Cmd+L, like VS Code: selects the whole line, and the next one on each press.
    override func selectLine(_ sender: Any?) {
        scrollingSmoothly { setSelectedRange(LineEdits.selectLine(selectedRange(), in: string)) }
    }

    /// Applies `edit` as one undo step that restores the old selection.
    /// - Parameter asUndoStep: false for typing (Enter), which undoes together with the typing around it.
    private func apply(_ edit: TextEdit?, asUndoStep: Bool = true) {
        guard isEditable, let edit else { return }
        if asUndoStep { breakUndoCoalescing() }
        guard shouldChangeText(in: edit.range, replacementString: edit.text) else { return }
        scrollingSmoothly {
            textStorage?.replaceCharacters(in: edit.range, with: NSAttributedString(string: edit.text, attributes: typingAttributes))
            didChangeText()
            setSelectedRange(edit.selection)
        }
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

/// Behind the text, the selection (see `drawSelection`). A subview of the text view (same
/// coordinates), so it scrolls with the text. Clicks pass through to the text.
@MainActor
private final class SelectionView: NSView {
    private unowned let textView: EditorTextView

    init(textView: EditorTextView) {
        self.textView = textView
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        textView.drawSelection(in: dirtyRect)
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

extension EditorTextView: @MainActor NSTextLayoutManagerDelegate {
    func textLayoutManager(_ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: NSTextLocation, in textElement: NSTextElement) -> NSTextLayoutFragment {
        let fragment = LiftedTextLayoutFragment(textElement: textElement, range: textElement.elementRange)
        fragment.lift = textLift
        fragment.scale = scale
        redrawBesideText()
        guard let text = (textElement as? NSTextParagraph)?.attributedString, text.length > 0 else { return fragment }
        let attributes = text.attributes(at: 0, effectiveRange: nil)
        fragment.block = (attributes[.flyderBlock] as? String).flatMap(Markdown.Block.init(rawValue:))
        if let block = fragment.block { fragment.blockColor = block == .quote ? EditorTheme.quoteBar : EditorTheme.codeBlockBackground }
        return fragment
    }
}

/// Draws its text `lift` points higher, leaving its layout (and so the caret, selection and
/// clicks) unchanged. Behind the text it draws its Markdown block: a code block's band or a
/// quote's bar (F19), so they always scroll and lay out with their lines.
private final class LiftedTextLayoutFragment: NSTextLayoutFragment {
    var lift: CGFloat = 0
    /// `EditorTextView.scale`.
    var scale: CGFloat = 1
    var block: Markdown.Block?
    /// Set with `block`; resolved for the current appearance when drawn.
    var blockColor: NSColor?

    /// How far a code block's band reaches past the text on each side, and its corners.
    private var bandOutset: CGFloat { (8 * scale).rounded() }
    private var bandRadius: CGFloat { 6 * scale }

    override var renderingSurfaceBounds: CGRect {
        let bounds = super.renderingSurfaceBounds
        let lifted = bounds.union(bounds.offsetBy(dx: 0, dy: -lift))
        return blockRect.map(lifted.union) ?? lifted
    }

    /// Where the block is drawn, relative to the fragment.
    private var blockRect: CGRect? {
        guard let block else { return nil }
        // Up to the last line with text: after a final newline, the last fragment also holds
        // the empty line below it.
        let height = textLineFragments.last { $0.characterRange.length > 0 }?.typographicBounds.maxY ?? layoutFragmentFrame.height
        if block == .quote { return CGRect(x: -bandOutset, y: 0, width: (2 * scale).rounded(), height: height) }
        // The band spans the text's width; without wrapping, the visible width.
        var width = textLayoutManager?.textContainer?.size.width ?? 0
        if width > 10_000 || width <= 0 { width = textLayoutManager?.textViewportLayoutController.viewportBounds.width ?? 0 }
        return CGRect(x: -bandOutset, y: 0, width: width + bandOutset * 2, height: height)
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        if let block, let color = blockColor?.cgColor, let rect = blockRect?.offsetBy(dx: point.x, dy: point.y) {
            context.saveGState()
            if block == .quote {
                context.setFillColor(color)
                context.fill(rect)
            } else {
                // Rounded only at the block's first and last line: the shape reaches past
                // the other edges and is clipped there.
                var shape = rect
                if block != .codeStart { shape.origin.y -= bandRadius; shape.size.height += bandRadius }
                if block != .codeEnd { shape.size.height += bandRadius }
                context.clip(to: rect)
                context.addPath(CGPath(roundedRect: shape, cornerWidth: bandRadius, cornerHeight: bandRadius, transform: nil))
                context.setFillColor(color)
                context.fillPath()
            }
            context.restoreGState()
        }
        super.draw(at: CGPoint(x: point.x, y: point.y - lift), in: context)
    }
}

/// The editor's caret: a bar in `color` that stays solid while the caret moves, then blinks
/// with a soft fade.
@MainActor
private final class CaretView: NSView {
    var color: NSColor = .controlAccentColor {
        didSet { needsDisplay = true }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = color.cgColor }  // resolved for the view's appearance
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func restartBlink() {
        guard let layer else { return }
        layer.removeAnimation(forKey: "blink")
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 1, 0, 0, 1]
        blink.keyTimes = [0, 0.4, 0.55, 0.9, 1]
        blink.duration = 1.1
        blink.repeatCount = .infinity
        // Solid for a moment after each move, like VS Code.
        blink.beginTime = CACurrentMediaTime() + 0.5
        blink.fillMode = .backwards
        layer.add(blink, forKey: "blink")
    }
}
