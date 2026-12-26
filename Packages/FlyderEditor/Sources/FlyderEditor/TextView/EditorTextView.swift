import AppKit
import FlyderText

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
        // Where the caret sits in the view, kept within it.
        let before = caretRect(at: cursor.head, upstream: cursor.upstream)?.minY ?? origin.y
        let onScreen = min(max(before - origin.y, 0), max(clipView.bounds.height - lineHeight, 0))
        withoutScrolling {
            for _ in 0..<lines { perform(down ? .down : .up, extend: select) }
        }
        // The view follows the caret to the same place on screen.
        guard let y = scrollY(caretAt: onScreen) else { return }
        scrollSmoothly(to: NSPoint(x: origin.x, y: y), caretAt: onScreen, restart: true)
    }

    /// Where the view's top goes for the caret to be `onScreen` points below it, within the text.
    private func scrollY(caretAt onScreen: CGFloat) -> CGFloat? {
        guard let clipView = enclosingScrollView?.contentView, let caret = caretRect(at: cursor.head, upstream: cursor.upstream) else { return nil }
        return min(max(caret.minY - onScreen, 0), max(frame.height - clipView.bounds.height, 0))
    }

    // MARK: Smooth keyboard scrolling, like VS Code

    /// Lines kept in view past the caret when the keyboard moves it.
    private static let caretMargin: CGFloat = 5

    private struct ScrollAnimation {
        var from: NSPoint, to: NSPoint, start: CFTimeInterval
        /// Where the last frame left the view: anything else means TextKit 2 moved it.
        var current: NSPoint
        /// The caret is kept this far below the view's top, re-aimed every frame: TextKit 2 moves
        /// the view and the text while it lays out the text coming into view (estimated line
        /// heights become real ones), and a target worked out once would then stop short.
        var caretAt: CGFloat
        /// A held key: the view goes straight to the target, still re-aimed until the animation ends.
        var isImmediate = false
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
    /// - Parameter always: scroll to the caret even when it didn't move.
    private func scrollingSmoothly(always: Bool = false, _ command: () -> Void) {
        guard !isScrollingSmoothly, let clipView = enclosingScrollView?.contentView else { return command() }
        isScrollingSmoothly = true
        defer { isScrollingSmoothly = false }
        let before = cursor, origin = clipView.bounds.origin
        command()
        // Sideways, AppKit's own reveal (for unwrapped lines) is kept.
        if always || cursor != before, clipView.bounds.origin == origin { scrollRangeToVisible(NSRange(location: cursor.head, length: 0)) }
        let jumped = clipView.bounds.origin
        if jumped != origin { clipView.scroll(to: origin) }
        guard always || cursor != before || jumped != origin,
              let lineHeight = defaultParagraphStyle?.minimumLineHeight,
              let caret = caretRect(at: cursor.head, upstream: cursor.upstream) else { return }
        let y = CaretScroll.target(
            caret: caret.minY...caret.maxY, top: scrollDestination.y, height: clipView.bounds.height,
            contentHeight: frame.height, margin: Self.caretMargin * lineHeight
        )
        scrollSmoothly(to: NSPoint(x: jumped.x, y: y), caretAt: caret.minY - y)
    }

    /// The caret's line rectangle at `offset`, in view coordinates. `upstream`: at a wrap, at the
    /// end of the line above instead of the start of the next one.
    private func caretRect(at offset: Int, upstream: Bool = false) -> NSRect? {
        if upstream, let line = visualLine(at: offset, upstream: true), !line.isLast, NSMaxRange(line.range) == offset,
           let above = caretRect(at: line.range.location), let last = segmentRect(NSRange(location: offset - 1, length: 1)) {
            return NSRect(x: last.maxX, y: above.minY, width: above.width, height: above.height)
        }
        return segmentRect(NSRange(location: offset, length: 0))
    }

    /// Where the text in `range` is laid out (for an empty range, the caret's line), in view coordinates.
    private func segmentRect(_ range: NSRange) -> NSRect? {
        let offset = range.location
        guard let layout = textLayoutManager, let content = layout.textContentManager,
              let location = content.location(content.documentRange.location, offsetBy: offset),
              let end = content.location(location, offsetBy: range.length),
              let textRange = NSTextRange(location: location, end: end) else { return nil }
        var rect: NSRect?
        layout.enumerateTextSegments(in: textRange, type: .standard, options: [.rangeNotRequired]) { _, frame, _, _ in
            rect = frame
            return false
        }
        let origin = textContainerOrigin
        return rect.map { $0.offsetBy(dx: origin.x, dy: origin.y) }
    }

    /// - Parameter restart: start again even when already headed to `target` (paging re-aims it).
    private func scrollSmoothly(to target: NSPoint, caretAt: CGFloat, restart: Bool = false) {
        guard let clipView = enclosingScrollView?.contentView else { return }
        let origin = clipView.bounds.origin
        // A held key repeats faster than the animation: each repeat would restart it, and the view
        // would fall behind the caret. Repeats go straight there.
        let isRepeat = NSApp.currentEvent.map { $0.type == .keyDown && $0.isARepeat } ?? false
        guard restart || target != scrollDestination || scrollAnimation == nil && target != origin else { return }
        scrollAnimation = ScrollAnimation(from: origin, to: target, start: CACurrentMediaTime(), current: origin, caretAt: caretAt, isImmediate: isRepeat)
        if isRepeat {
            clipView.scroll(to: target)
            enclosingScrollView?.reflectScrolledClipView(clipView)
            scrollAnimation?.current = clipView.bounds.origin
        }
        if scrollLink == nil {
            let link = displayLink(target: self, selector: #selector(stepScrollAnimation(_:)))
            link.add(to: .main, forMode: .common)
            scrollLink = link
        }
    }

    @objc private func stepScrollAnimation(_ link: CADisplayLink) {
        guard let clipView = enclosingScrollView?.contentView, var animation = scrollAnimation else { return stopScrollAnimation() }
        if clipView.bounds.origin != animation.current {
            // TextKit 2 moved the view while laying out text. Carry on from there.
            animation.from.y += clipView.bounds.origin.y - animation.current.y
            animation.current = clipView.bounds.origin
        }
        if let y = scrollY(caretAt: animation.caretAt) { animation.to.y = y }
        let progress = (link.targetTimestamp - animation.start) / CaretScroll.duration
        let size = clipView.bounds.size
        let point = animation.isImmediate ? animation.to : NSPoint(
            x: CaretScroll.position(from: animation.from.x, to: animation.to.x, viewport: size.width, progress: progress),
            y: CaretScroll.position(from: animation.from.y, to: animation.to.y, viewport: size.height, progress: progress)
        )
        clipView.scroll(to: point)
        enclosingScrollView?.reflectScrolledClipView(clipView)
        animation.current = clipView.bounds.origin
        scrollAnimation = animation
        if progress >= 1 { stopScrollAnimation() }
    }

    /// Scrolling with the mouse or trackpad takes over from a keyboard scroll.
    override func scrollWheel(with event: NSEvent) {
        stopScrollAnimation()
        super.scrollWheel(with: event)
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
        // Cmd+Fn+Delete deletes to the line end, like VS Code (macOS has no binding for it).
        if modifiers == .command, event.keyCode == 117 {
            return scrollingSmoothly { delete(toLineEdge: .forward) }
        }
        // Ctrl+Option+Left/Right move by word parts (Shift selects), and Ctrl+Option+Delete /
        // Ctrl+Option+Fn+Delete delete by them, like VS Code.
        if modifiers.subtracting(.shift) == [.control, .option], let text = textStorage?.mutableString {
            switch (event.keyCode, modifiers.contains(.shift)) {
            case (123, let extend): return scrollingSmoothly { perform(.partLeft, extend: extend) }
            case (124, let extend): return scrollingSmoothly { perform(.partRight, extend: extend) }
            case (51, false): return scrollingSmoothly { delete(WordMove.deletePartLeft(from: cursor.head, in: text)) }
            case (117, false): return scrollingSmoothly { delete(WordMove.deletePartRight(from: cursor.head, in: text)) }
            default: break
            }
        }
        // Home / End move to the line start / end, like VS Code (macOS only scrolls).
        if modifiers.subtracting(.shift).isEmpty, event.keyCode == 115 || event.keyCode == 119 {
            scrollingSmoothly { perform(event.keyCode == 115 ? .lineStart : .lineEnd, extend: modifiers.contains(.shift)) }
            return
        }
        super.keyDown(with: event)
    }

    override func doCommand(by selector: Selector) {
        // Page Up/Down scroll the view themselves, keeping the caret's place on screen; the
        // caret-in-view scroll would then move it again, to its own margin.
        if Self.pageCommands.contains(selector) { return super.doCommand(by: selector) }
        scrollingSmoothly { run(selector) }
    }

    private static let pageCommands: Set<Selector> = [
        #selector(scrollPageDown(_:)), #selector(scrollPageUp(_:)), #selector(pageDown(_:)), #selector(pageUp(_:)),
        #selector(pageDownAndModifySelection(_:)), #selector(pageUpAndModifySelection(_:))
    ]

    private func run(_ selector: Selector) {
        if let (move, extend) = Self.moves[selector] { return perform(move, extend: extend) }
        switch selector {
        case #selector(deleteWordBackward(_:)): delete(textStorage.flatMap { WordMove.deleteLeft(from: cursor.head, in: $0.mutableString) })
        case #selector(deleteWordForward(_:)): delete(textStorage.flatMap { WordMove.deleteRight(from: cursor.head, in: $0.mutableString) })
        case #selector(deleteToBeginningOfLine(_:)): delete(toLineEdge: .backward)
        case #selector(deleteToEndOfLine(_:)): delete(toLineEdge: .forward)
        // Tab indents when the selection spans lines, and inserts one indentation level otherwise.
        case #selector(insertTab(_:)) where (selectedText as NSString).contains("\n"): indentLines(nil)
        case #selector(insertTab(_:)): insertText(indentUnit, replacementRange: selectedRange())
        case #selector(insertBacktab(_:)): outdentLines(nil)
        case #selector(insertNewline(_:)):
            if let text = textStorage?.mutableString { apply(Newline.edit(selectedRange(), in: text, markdown: isMarkdown), asUndoStep: false) }
        default:
            super.doCommand(by: selector)
        }
    }

    private var selectedText: String { (string as NSString).substring(with: selectedRange()) }

    /// Selects `range` and scrolls smoothly to it.
    func reveal(_ range: NSRange) {
        scrollingSmoothly(always: true) { setSelectedRange(range) }
    }

    // MARK: Cursor, like VS Code

    /// The selection's ends: `anchor` stays put and `head` moves, with the caret, like VS Code.
    private struct Cursor: Equatable {
        var anchor = 0, head = 0
        /// At a wrap, the head is at the end of the line above, not the start of the next one
        /// (the same offset).
        var upstream = false
        /// Where Up/Down keep the caret across shorter lines; nil after other moves.
        var x: CGFloat?
    }
    private var cursor = Cursor()
    /// While a move sets the selection, so its cursor isn't guessed from the range.
    private var isMovingCursor = false

    /// The cursor for a selection made some other way (the mouse, Select All, find): the end
    /// away from the previous anchor moves, or the end of the selection when neither end is it.
    private func guessCursor(for range: NSRange) -> Cursor {
        if range.length == 0 { return Cursor(anchor: range.location, head: range.location) }
        if cursor.anchor == NSMaxRange(range) { return Cursor(anchor: NSMaxRange(range), head: range.location) }
        return Cursor(anchor: range.location, head: NSMaxRange(range))
    }

    /// The I-beam shows only where nothing covers the text (like the palette): AppKit keeps
    /// sending these events while the mouse is over a view on top.
    override func mouseMoved(with event: NSEvent) {
        if isUnderMouse(event) { super.mouseMoved(with: event) }
    }

    override func cursorUpdate(with event: NSEvent) {
        if isUnderMouse(event) { super.cursorUpdate(with: event) }
    }

    private func isUnderMouse(_ event: NSEvent) -> Bool {
        guard let content = window?.contentView, let frame = content.superview else { return true }
        return content.hitTest(frame.convert(event.locationInWindow, from: nil))?.isDescendant(of: self) ?? false
    }

    /// Double-click selects like VS Code (`WordMove.word(at:in:)`), and dragging from it keeps
    /// that word, taking whole words where the mouse is inside one and following it exactly
    /// elsewhere. TextKit 2 picks words its own way, so this press is tracked here.
    override func mouseDown(with event: NSEvent) {
        guard event.clickCount == 2, event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              let text = textStorage?.mutableString, let window else { return super.mouseDown(with: event) }
        let word = WordMove.word(at: offset(at: event), in: text)
        setCursor(Cursor(anchor: word.location, head: NSMaxRange(word)), stillSelecting: true)
        NSEvent.startPeriodicEvents(afterDelay: 0.1, withPeriod: 0.05)
        defer { NSEvent.stopPeriodicEvents() }
        var last = event
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .periodic]) {
            if next.type != .periodic { last = next }
            autoscroll(with: last)
            let mouse = offset(at: last)
            let cursor = if mouse < word.location {
                Cursor(anchor: NSMaxRange(word), head: WordMove.word(inside: mouse, in: text)?.location ?? mouse)
            } else if mouse > NSMaxRange(word) {
                Cursor(anchor: word.location, head: WordMove.word(inside: mouse, in: text).map(NSMaxRange) ?? mouse)
            } else {
                Cursor(anchor: word.location, head: NSMaxRange(word))
            }
            setCursor(cursor, stillSelecting: next.type != .leftMouseUp)
            if next.type == .leftMouseUp { break }
        }
    }

    private func offset(at event: NSEvent) -> Int {
        characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
    }

    private enum Move {
        case left, right, up, down, wordLeft, wordRight, partLeft, partRight, lineStart, lineEnd, paragraphStart, paragraphEnd, documentStart, documentEnd
    }

    /// The keyboard's moves (macOS key bindings) and whether they extend the selection.
    private static let moves: [Selector: (Move, Bool)] = [
        #selector(moveLeft(_:)): (.left, false), #selector(moveBackward(_:)): (.left, false),
        #selector(moveLeftAndModifySelection(_:)): (.left, true), #selector(moveBackwardAndModifySelection(_:)): (.left, true),
        #selector(moveRight(_:)): (.right, false), #selector(moveForward(_:)): (.right, false),
        #selector(moveRightAndModifySelection(_:)): (.right, true), #selector(moveForwardAndModifySelection(_:)): (.right, true),
        #selector(moveUp(_:)): (.up, false), #selector(moveUpAndModifySelection(_:)): (.up, true),
        #selector(moveDown(_:)): (.down, false), #selector(moveDownAndModifySelection(_:)): (.down, true),
        #selector(moveWordLeft(_:)): (.wordLeft, false), #selector(moveWordBackward(_:)): (.wordLeft, false),
        #selector(moveWordLeftAndModifySelection(_:)): (.wordLeft, true), #selector(moveWordBackwardAndModifySelection(_:)): (.wordLeft, true),
        #selector(moveWordRight(_:)): (.wordRight, false), #selector(moveWordForward(_:)): (.wordRight, false),
        #selector(moveWordRightAndModifySelection(_:)): (.wordRight, true), #selector(moveWordForwardAndModifySelection(_:)): (.wordRight, true),
        #selector(moveToLeftEndOfLine(_:)): (.lineStart, false), #selector(moveToBeginningOfLine(_:)): (.lineStart, false),
        #selector(moveToLeftEndOfLineAndModifySelection(_:)): (.lineStart, true), #selector(moveToBeginningOfLineAndModifySelection(_:)): (.lineStart, true),
        #selector(moveToRightEndOfLine(_:)): (.lineEnd, false), #selector(moveToEndOfLine(_:)): (.lineEnd, false),
        #selector(moveToRightEndOfLineAndModifySelection(_:)): (.lineEnd, true), #selector(moveToEndOfLineAndModifySelection(_:)): (.lineEnd, true),
        #selector(moveToBeginningOfParagraph(_:)): (.paragraphStart, false), #selector(moveToBeginningOfParagraphAndModifySelection(_:)): (.paragraphStart, true),
        #selector(moveToEndOfParagraph(_:)): (.paragraphEnd, false), #selector(moveToEndOfParagraphAndModifySelection(_:)): (.paragraphEnd, true),
        #selector(moveToBeginningOfDocument(_:)): (.documentStart, false), #selector(moveToBeginningOfDocumentAndModifySelection(_:)): (.documentStart, true),
        #selector(moveToEndOfDocument(_:)): (.documentEnd, false), #selector(moveToEndOfDocumentAndModifySelection(_:)): (.documentEnd, true),
    ]

    /// Moves the head (and, without `extend`, the anchor with it) like VS Code's cursor commands.
    private func perform(_ move: Move, extend: Bool) {
        guard let text = textStorage?.mutableString else { return }
        let range = selectedRange()
        // Without Shift, Left/Right/Up/Down first leave a selection at its start or end.
        let collapses = range.length > 0 && !extend
        let head = cursor.head
        var upstream = false
        var x: CGFloat?
        let target: Int
        switch move {
        case .left: target = collapses ? range.location : (head > 0 ? text.rangeOfComposedCharacterSequence(at: head - 1).location : 0)
        case .right: target = collapses ? NSMaxRange(range) : (head < text.length ? NSMaxRange(text.rangeOfComposedCharacterSequence(at: head)) : head)
        case .up, .down:
            let from = collapses ? (move == .up ? range.location : NSMaxRange(range)) : head
            (target, upstream, x) = vertical(from: from, upstream: !collapses && cursor.upstream, x: collapses ? nil : cursor.x, down: move == .down)
        case .wordLeft: target = WordMove.left(from: head, in: text)
        case .wordRight: target = WordMove.right(from: head, in: text)
        case .partLeft: target = WordMove.partLeft(from: head, in: text)
        case .partRight: target = WordMove.partRight(from: head, in: text)
        case .lineStart: target = lineStart(from: head, in: text)
        case .lineEnd: (target, upstream) = lineEnd(from: head, in: text)
        case .paragraphStart: target = text.paragraphRange(for: NSRange(location: head, length: 0)).location
        case .paragraphEnd: target = paragraphEnd(of: head, in: text)
        case .documentStart: target = 0
        case .documentEnd: target = text.length
        }
        setCursor(Cursor(anchor: extend ? cursor.anchor : target, head: target, upstream: upstream, x: x), stillSelecting: false)
    }

    private func setCursor(_ new: Cursor, stillSelecting: Bool) {
        cursor = new
        isMovingCursor = true
        defer { isMovingCursor = false }
        let range = NSRange(location: min(new.anchor, new.head), length: abs(new.head - new.anchor))
        setSelectedRange(range, affinity: new.upstream ? .upstream : .downstream, stillSelecting: stillSelecting)
    }

    /// Up/Down from `offset`: where a click would land on the line above or below, at `x` (kept
    /// from the first move, so shorter lines don't pull the caret left for good). On the first or
    /// last line they go to the text's start or end, like VS Code, still keeping `x` for the
    /// move back (unless already there).
    private func vertical(from offset: Int, upstream: Bool, x: CGFloat?, down: Bool) -> (Int, Bool, CGFloat?) {
        let edgeOffset = down ? textStorage?.length ?? 0 : 0
        guard let layout = textLayoutManager, let content = layout.textContentManager,
              let line = caretRect(at: offset, upstream: upstream) else { return (edgeOffset, false, nil) }
        let origin = textContainerOrigin
        let x = x ?? line.minX
        let edge = (edgeOffset, false, offset == edgeOffset ? nil : x)
        let point = CGPoint(x: x - origin.x, y: (down ? line.maxY + 1 : line.minY - 1) - origin.y)
        layout.ensureLayout(for: CGRect(x: 0, y: point.y, width: 1, height: 1))
        guard point.y >= 0, point.y < layout.usageBoundsForTextContainer.maxY,
              let caret = layout.textSelectionNavigation.textSelections(
                interactingAt: point, inContainerAt: layout.documentRange.location, anchors: [], modifiers: [], selecting: false, bounds: .zero
              ).first,
              let target = caret.textRanges.first?.location else { return edge }
        return (content.offset(from: layout.documentRange.location, to: target), caret.affinity == .upstream, x)
    }

    /// The wrapped (visual) line at `offset`: its range without the line break, and whether it's
    /// its paragraph's first and last. `upstream`: at a wrap, the line that ends there.
    private func visualLine(at offset: Int, upstream: Bool) -> (range: NSRange, isFirst: Bool, isLast: Bool)? {
        guard let layout = textLayoutManager, let content = layout.textContentManager, let text = textStorage?.mutableString,
              text.length > 0 else { return nil }
        // After a final line break: the empty last line.
        if offset == text.length, text.character(at: text.length - 1) == 10 { return (NSRange(location: offset, length: 0), true, true) }
        let documentStart = layout.documentRange.location
        guard let location = content.location(documentStart, offsetBy: min(offset, text.length - 1)) else { return nil }
        layout.ensureLayout(for: NSTextRange(location: location))
        guard let fragment = layout.textLayoutFragment(for: location) else { return nil }
        let start = content.offset(from: documentStart, to: fragment.rangeInElement.location)
        let lines = fragment.textLineFragments.map { NSRange(location: start + $0.characterRange.location, length: $0.characterRange.length) }
            .filter { $0.length > 0 }
        guard var index = lines.lastIndex(where: { $0.location <= offset }) else { return nil }
        if upstream, index > 0, lines[index].location == offset { index -= 1 }
        var range = lines[index]
        let isLast = index == lines.count - 1
        if isLast { range.length = paragraphEnd(of: range.location, in: text) - range.location }
        return (range, index == 0, isLast)
    }

    /// Where the paragraph (the line between line breaks) at `offset` ends, before its line break.
    private func paragraphEnd(of offset: Int, in text: NSString) -> Int {
        var end = 0
        text.getParagraphStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: offset, length: 0))
        return end
    }

    /// Cmd+Left / Home, like VS Code: on a wrapped line, its start first; then the paragraph's
    /// first non-blank character, then its start, back and forth.
    private func lineStart(from head: Int, in text: NSString) -> Int {
        func firstNonBlank(_ range: NSRange) -> Int {
            var index = range.location
            while index < NSMaxRange(range), [0x20, 0x09].contains(text.character(at: index)) { index += 1 }
            return index < NSMaxRange(range) ? index : range.location
        }
        let paragraph = text.paragraphRange(for: NSRange(location: head, length: 0))
        let contents = NSRange(location: paragraph.location, length: paragraphEnd(of: head, in: text) - paragraph.location)
        if let line = visualLine(at: head, upstream: cursor.upstream), !line.isFirst, head != firstNonBlank(line.range) {
            return firstNonBlank(line.range)
        }
        let first = firstNonBlank(contents)
        return head == first ? contents.location : first
    }

    /// Cmd+Right / End, like VS Code: on a wrapped line, its end first (upstream), then the
    /// paragraph's end.
    private func lineEnd(from head: Int, in text: NSString) -> (Int, Bool) {
        guard let line = visualLine(at: head, upstream: cursor.upstream), !line.isLast, head != NSMaxRange(line.range) else {
            return (paragraphEnd(of: head, in: text), false)
        }
        return (NSMaxRange(line.range), true)
    }

    /// Deletes `range`, or the selection if there is one. Each delete is its own undo step.
    private func delete(_ range: NSRange?) {
        guard selectedRange().length == 0 else { return deleteBackward(nil) }
        guard let range, range.length > 0 else { return }
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: "") else { return }
        textStorage?.replaceCharacters(in: range, with: "")
        didChangeText()
        setSelectedRange(NSRange(location: range.location, length: 0))
    }

    private enum Side { case backward, forward }

    /// Cmd+Delete (Delete All Left) and Cmd+Fn+Delete (Delete All Right), like VS Code: to the
    /// paragraph's start or end, or the line break when already there. With a selection, Delete
    /// All Left also takes the start of its first line.
    private func delete(toLineEdge side: Side) {
        guard let text = textStorage?.mutableString else { return }
        let range = selectedRange()
        let paragraph = text.paragraphRange(for: NSRange(location: range.location, length: 0))
        switch side {
        case .backward where range.length > 0:
            delete(range: NSRange(location: paragraph.location, length: NSMaxRange(range) - paragraph.location))
        case .backward:
            let start = range.location > paragraph.location ? paragraph.location : (range.location > 0 ? paragraphEnd(of: range.location - 1, in: text) : 0)
            delete(NSRange(location: start, length: range.location - start))
        case .forward where range.length > 0:
            deleteBackward(nil)
        case .forward:
            let end = paragraphEnd(of: range.location, in: text)
            delete(NSRange(location: range.location, length: (range.location < end ? end : NSMaxRange(paragraph)) - range.location))
        }
    }

    /// Deletes `range` even with a selection.
    private func delete(range: NSRange) {
        setSelectedRange(NSRange(location: range.location, length: 0))
        delete(range)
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
        if !isMovingCursor { cursor = guessCursor(for: selectedRange()) }
        selectionView.setNeedsDisplay(visibleRect)
        updateCaret()
        if !stillSelecting { recordSelectionChange() }
        // The current line's number is brighter.
        redrawLineNumbers()
    }

    // MARK: Search matches (F21)

    /// Matches to highlight, in order.
    var matches: [NSRange] = [] {
        didSet { if matches != oldValue { selectionView.setNeedsDisplay(visibleRect) } }
    }
    /// The selected match: it stands out more than a selection does.
    var currentMatch: NSRange? {
        didSet { if currentMatch != oldValue { selectionView.setNeedsDisplay(visibleRect) } }
    }

    /// Draws the selection and the search matches in `rect`, like VS Code: behind their
    /// characters only (so spaces at a line's end show), the full height of each line (no gaps
    /// between lines), and one space wide for a selected line break (so empty lines show too).
    /// AppKit's own selection is clear (`selectedTextAttributes`). Only laid-out (visible) lines
    /// are drawn.
    fileprivate func drawSelection(in rect: NSRect) {
        let selected = selectedRanges.map(\.rangeValue).filter { $0.length > 0 && $0 != currentMatch }
        guard !selected.isEmpty || !matches.isEmpty, let layout = textLayoutManager, let content = layout.textContentManager,
              let text = textStorage?.mutableString else { return }
        let origin = textContainerOrigin
        let documentStart = layout.documentRange.location
        let breakWidth = (" " as NSString).size(withAttributes: [.font: font ?? NSFont.systemFont(ofSize: 13)]).width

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
                func fill(_ range: NSRange, _ color: NSColor) {
                    let from = max(range.location, start), to = min(NSMaxRange(range), end)
                    let selectsBreak = endsWithBreak && range.location <= end && NSMaxRange(range) > end
                    guard from < to || selectsBreak else { return }
                    color.setFill()
                    let bounds = line.typographicBounds
                    let minX = line.locationForCharacter(at: from - fragmentStart).x
                    let maxX = line.locationForCharacter(at: max(from, to) - fragmentStart).x + (selectsBreak ? breakWidth : 0)
                    NSRect(
                        x: origin.x + frame.minX + bounds.minX + minX, y: origin.y + frame.minY + bounds.minY,
                        width: maxX - minX, height: bounds.height
                    ).fill()
                }
                // Matches don't overlap, so only the one before the line's first can reach into it.
                var index = max(matches.firstIndex(startingAtOrAfter: start) - 1, 0)
                while index < matches.count, matches[index].location <= end {
                    fill(matches[index], matches[index] == currentMatch ? theme.currentMatch : theme.match)
                    index += 1
                }
                for range in selected { fill(range, theme.selection) }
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

    @objc func swapSelectionEnds(_ sender: Any?) {
        guard cursor.anchor != cursor.head else { return }
        scrollingSmoothly { setCursor(Cursor(anchor: cursor.head, head: cursor.anchor), stillSelecting: false) }
    }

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

    /// Shows the caret at the selection's moving end while the editor has the keyboard, the full
    /// height of its line, like VS Code (so a selection shows which way it grows), and restarts its blink.
    private func updateCaret() {
        // Mid-edit (e.g. the line numbers narrow while a deleted line is processed), TextKit
        // hasn't caught up with the text: asking it for layout reads past the text's end. Every
        // edit sets the selection once it's done, which places the caret.
        guard textStorage?.editedMask.isEmpty != false else { return }
        guard isEditable, window?.isKeyWindow == true, window?.firstResponder === self,
              let line = caretRect(at: cursor.head, upstream: cursor.upstream) else {
            caretView.isHidden = true
            return
        }
        let scale = window?.backingScaleFactor ?? 2
        // Spaces at the end of a wrapped line hang past the edge; the caret stays in view.
        var left = line.minX
        if let container = textContainer, container.widthTracksTextView {
            left = min(left, textContainerOrigin.x + container.size.width - container.lineFragmentPadding)
        }
        let x = ((left - caretWidth / 2) * scale).rounded() / scale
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

    /// The selection is drawn by `SelectionView`. AppKit's own is clear while the app is
    /// active (`selectedTextAttributes`), but has no setting for when it isn't: it then draws
    /// gray blocks over the text. TextKit 2 draws it in this view, so it's made transparent
    /// (AppKit shows it again when hidden).
    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        if NSStringFromClass(type(of: subview)) == "_NSTextSelectionView" { subview.alphaValue = 0 }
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
            // Both 4.5:1 on the editor; the system's tertiary label color was about 1.8:1.
            let color: NSColor = line == currentLine ? theme.secondaryText : EditorTheme.markup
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

    // MARK: Cut, copy and paste lines, like VS Code

    /// Where Cut, Copy and Paste go: tests use their own, to leave the clipboard alone.
    var pasteboard = NSPasteboard.general

    /// Cmd+C with nothing selected copies the whole line.
    override func copy(_ sender: Any?) {
        pasteboard.clearContents()
        let selection = selectedRange()
        guard selection.length == 0 else { return _ = writeSelection(to: pasteboard, types: writablePasteboardTypes) }
        pasteboard.declareTypes([.string, .flyderLine], owner: nil)
        pasteboard.setString(LineEdits.copiedLine(at: selection.location, in: string), forType: .string)
        pasteboard.setData(Data(), forType: .flyderLine)
    }

    /// Cmd+X with nothing selected cuts the whole line.
    override func cut(_ sender: Any?) {
        guard isEditable else { return }
        let selection = selectedRange()
        copy(sender)
        if selection.length > 0 { return delete(sender) }
        apply(LineEdits.delete(selection, in: string))
    }

    /// Pasting a line copied (or cut) that way, with nothing selected, puts it above the caret's line.
    override func paste(_ sender: Any?) {
        let selection = selectedRange()
        guard selection.length == 0, pasteboard.types?.contains(.flyderLine) == true,
              let line = pasteboard.string(forType: .string) else { return _ = readSelection(from: pasteboard) }
        apply(LineEdits.pasteLine(line, at: selection.location, in: string))
    }

    /// AppKit turns Cut and Copy off when nothing is selected.
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)): true
        case #selector(cut(_:)): isEditable
        default: super.validateUserInterfaceItem(item)
        }
    }

    /// Cmd+L, like VS Code: selects the whole line, and the next one on each press.
    override func selectLine(_ sender: Any?) {
        scrollingSmoothly { setSelectedRange(LineEdits.selectLine(selectedRange(), in: string)) }
    }

    /// Applies `edit` as one undo step that restores the old selection.
    /// - Parameter asUndoStep: false for typing (Enter), which undoes together with the typing around it.
    func apply(_ edit: TextEdit?, asUndoStep: Bool = true) {
        guard isEditable, let edit else { return }
        // The caret stays at the same end of the selection, like VS Code. (Read before the
        // edit: AppKit moves the selection with the text.)
        let headFirst = cursor.head < cursor.anchor
        // Before AppKit registers the text's undo, so undo runs it after the text's.
        if asUndoStep { registerCursorUndo(cursor) }
        guard shouldChangeText(in: edit.range, replacementString: edit.text) else { return }
        scrollingSmoothly {
            textStorage?.replaceCharacters(in: edit.range, with: NSAttributedString(string: edit.text, attributes: typingAttributes))
            didChangeText()
            let selection = edit.selection
            setCursor(Cursor(anchor: headFirst ? NSMaxRange(selection) : selection.location, head: headFirst ? selection.location : NSMaxRange(selection)), stillSelecting: false)
        }
        if asUndoStep { registerCursorUndo(cursor) }
    }

    /// Undo and redo put the caret back where it was, like VS Code (AppKit restores only the
    /// text). Registered before an edit (run last on undo: the caret before it) and after it
    /// (run last on redo: the caret after it); each run registers its own way back.
    private func registerCursorUndo(_ target: Cursor) {
        undoManager?.registerUndo(withTarget: self) { view in
            MainActor.assumeIsolated {
                view.registerCursorUndo(view.cursor)
                view.setCursor(target, stillSelecting: false)
            }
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

/// Behind the text, the selection and search matches (see `drawSelection`). A subview of the text view (same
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
        let fragment = BlockLayoutFragment(for: textElement)
        fragment.lift = textLift
        fragment.scale = scale
        redrawBesideText()
        return fragment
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

extension NSPasteboard.PasteboardType {
    /// Marks a whole line copied with nothing selected, so pasting it goes above the caret's line.
    static let flyderLine = NSPasteboard.PasteboardType("com.goerwin.Flyder.line")
}
