import AppKit
@testable import FlyderEditor

/// The editor in an offscreen window, used like a person would: keys go through macOS's key
/// bindings (as typed on a keyboard), clicks are mouse events, and checks read what it draws.
///
/// Text is written with markers: `|` is the caret and `^` the other end of a selection, so
/// `"foo ^bar|"` is "bar" selected with the caret after it. `state` reads them back from the
/// screen: `|` is where the caret is drawn.
@MainActor
final class EditorDriver {
    /// A green accent, so the selection (a faint accent) is the only green drawn.
    let engine = TextViewEngine(theme: EditorTheme(accent: NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)))
    private let window: NSWindow
    private var textView: NSTextView { engine.view.documentView as! NSTextView }
    /// Drawn in a color nothing else uses, so it's easy to find.
    private static let caretColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)

    /// `wrapColumns`: makes the editor just wide enough for that many characters per line.
    convenience init(_ marked: String, width: CGFloat = 600, height: CGFloat = 400, wrap: Bool = true, wrapColumns: Int? = nil, markdown: Bool = false) {
        let (text, anchor, head) = Self.parse(marked)
        self.init(text: text, anchor: anchor, head: head, width: width, height: height, wrap: wrap, wrapColumns: wrapColumns, markdown: markdown)
    }

    /// For text that has the marker characters in it: the caret at `head` (and nil `anchor`: no selection).
    init(text: String, anchor: Int? = nil, head: Int, width: CGFloat = 600, height: CGFloat = 400, wrap: Bool = true, wrapColumns: Int? = nil, markdown: Bool = false) {
        _ = NSApplication.shared
        // Never on screen, so smooth scrolling doesn't run: checks of scrolling are e2e.
        window = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = engine.view
        var settings = EditorSettings()
        settings.wrap = wrap
        settings.caretColor = Self.caretColor
        engine.apply(settings)
        engine.highlightsMarkdown = markdown
        if let wrapColumns { fit(columns: wrapColumns) }
        let anchor = anchor ?? head
        engine.text = text
        engine.focus()
        // The anchor first, so the editor knows which end of the selection moves.
        textView.setSelectedRange(NSRange(location: anchor, length: 0))
        textView.setSelectedRange(NSRange(location: min(anchor, head), length: abs(head - anchor)))
    }

    var text: String { engine.text }

    var selection: NSRange { textView.selectedRange() }

    /// The caret's offset when nothing is selected (`state` also shows where it's drawn).
    var caret: Int {
        let selection = textView.selectedRange()
        precondition(selection.length == 0, "\(selection) is selected")
        return selection.location
    }

    private func fit(columns: Int) {
        let font = textView.font!
        let advance = ("0" as NSString).size(withAttributes: [.font: font]).width
        let container = textView.textContainer!.size.width
        let content = window.contentView!.frame.size
        window.setContentSize(NSSize(width: content.width + CGFloat(columns) * advance + 0.5 - container, height: content.height))
        engine.view.layoutSubtreeIfNeeded()
    }

    /// The text with `|` where the caret is drawn and `^` at the selection's other end.
    var state: String {
        let selection = textView.selectedRange()
        guard let head = drawnCaretOffset else { return "(no caret drawn) " + Self.mark(text, anchor: selection.location, head: NSMaxRange(selection)) }
        let anchor = head == selection.location ? NSMaxRange(selection) : selection.location
        return Self.mark(text, anchor: anchor, head: head)
    }

    // MARK: Keyboard

    /// Presses a shortcut like "opt+shift+left", "cmd+backspace", "ctrl+opt+fn+delete" or "a".
    func press(_ shortcut: String) {
        var parts = shortcut.split(separator: "+").map(String.init)
        let name = parts.removeLast()
        var modifiers: NSEvent.ModifierFlags = []
        for part in parts {
            switch part {
            case "cmd": modifiers.insert(.command)
            case "opt": modifiers.insert(.option)
            case "ctrl": modifiers.insert(.control)
            case "shift": modifiers.insert(.shift)
            case "fn": modifiers.insert(.function)
            default: preconditionFailure("unknown modifier \(part)")
            }
        }
        var (code, characters, isFunctionKey) = Self.keys[name] ?? (0, name, false)
        // Shift+Tab types a back tab.
        if name == "tab", modifiers.contains(.shift) { characters = String(UnicodeScalar(UInt16(NSBackTabCharacter))!) }
        if isFunctionKey { modifiers.insert(.function) }
        if (123...126).contains(code) { modifiers.insert(.numericPad) }
        send(code: code, characters: characters, modifiers: modifiers)
    }

    /// Presses `count` times.
    func press(_ shortcut: String, times count: Int) {
        for _ in 0..<count { press(shortcut) }
    }

    /// Types `text` one key at a time.
    func type(_ text: String) {
        for character in text { send(code: character == " " ? 49 : 0, characters: String(character), modifiers: []) }
    }

    /// Runs a command the way its menu item does: up the responder chain from the focus.
    func choose(_ action: Selector) {
        let handled = window.firstResponder?.tryToPerform(action, with: nil) ?? false
        precondition(handled, "nothing handles \(action)")
        endEvent()
    }

    func choose(_ action: Selector, times count: Int) {
        for _ in 0..<count { choose(action) }
    }

    func undo() { choose(Selector(("undo:"))) }
    func redo() { choose(Selector(("redo:"))) }

    private func send(code: UInt16, characters: String, modifiers: NSEvent.ModifierFlags) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        )!
        window.sendEvent(event)
        endEvent()
    }

    /// Lets the run loop turn once, as it does after each real event (it ends the undo group).
    private func endEvent() {
        RunLoop.main.run(mode: .default, before: Date())
    }

    private static func key(_ code: UInt16, _ unicode: Int, function: Bool = true) -> (UInt16, String, Bool) {
        (code, String(UnicodeScalar(UInt16(unicode))!), function)
    }

    private static let keys: [String: (UInt16, String, Bool)] = [
        "left": key(123, NSLeftArrowFunctionKey), "right": key(124, NSRightArrowFunctionKey),
        "up": key(126, NSUpArrowFunctionKey), "down": key(125, NSDownArrowFunctionKey),
        "home": key(115, NSHomeFunctionKey), "end": key(119, NSEndFunctionKey),
        "pageup": key(116, NSPageUpFunctionKey), "pagedown": key(121, NSPageDownFunctionKey),
        "delete": key(117, NSDeleteFunctionKey), "backspace": key(51, 0x7F, function: false),
        "enter": key(36, 0x0D, function: false), "tab": key(48, 0x09, function: false),
        "escape": key(53, 0x1B, function: false), "space": key(49, 0x20, function: false),
    ]

    // MARK: Mouse

    /// Clicks `count` times between the characters at `offset - 1` and `offset` (or, with
    /// `on`, over the character at `offset`), optionally dragging to another place before
    /// letting go.
    func click(at offset: Int, count: Int = 1, dragTo target: Int? = nil, shift: Bool = false) {
        click(point(at: offset), count: count, dragTo: target.map { point(at: $0) }, shift: shift)
    }

    /// Clicks over the character at `offset`, a bit right of its middle, where a click lands
    /// after it (like a person aiming at the character).
    func click(on offset: Int, count: Int = 1, dragTo target: Int? = nil) {
        click(point(on: offset), count: count, dragTo: target.map { point(on: $0) }, shift: false)
    }

    private func click(_ point: NSPoint, count: Int, dragTo target: NSPoint?, shift: Bool) {
        let modifiers: NSEvent.ModifierFlags = shift ? .shift : []
        func event(_ type: NSEvent.EventType, _ at: NSPoint, _ clicks: Int) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: at, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: clicks, pressure: 1
            )!
        }
        for clicks in 1...count {
            // The view tracks the press until the button is let go, so those events go first.
            if clicks == count, let target {
                for step in 1...5 {
                    let t = CGFloat(step) / 5
                    let at = NSPoint(x: point.x + (target.x - point.x) * t, y: point.y + (target.y - point.y) * t)
                    NSApp.postEvent(event(.leftMouseDragged, at, clicks), atStart: false)
                }
            }
            NSApp.postEvent(event(.leftMouseUp, clicks == count ? target ?? point : point, clicks), atStart: false)
            textView.mouseDown(with: event(.leftMouseDown, point, clicks))
        }
    }

    /// The window point where the caret at `offset` would be drawn, mid-line.
    private func point(at offset: Int) -> NSPoint {
        let rect = textView.firstRect(forCharacterRange: NSRange(location: offset, length: 0), actualRange: nil)
        return window.convertPoint(fromScreen: NSPoint(x: rect.minX, y: rect.midY))
    }

    private func point(on offset: Int) -> NSPoint {
        let rect = textView.firstRect(forCharacterRange: NSRange(location: offset, length: 1), actualRange: nil)
        return window.convertPoint(fromScreen: NSPoint(x: rect.minX + rect.width * 0.7, y: rect.midY))
    }

    // MARK: What's drawn

    /// The editor as drawn, in points from its top-left corner.
    func drawing() -> Drawing {
        let view = engine.view
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        return Drawing(rep: rep, size: view.bounds.size)
    }

    /// The caret's rectangle as drawn, in points from the editor's top-left corner.
    var drawnCaret: NSRect? {
        drawing().bounds { $0 == Pixel(red: 255, green: 0, blue: 255) }
    }

    /// Where the drawn caret is, as an offset in the text.
    private var drawnCaretOffset: Int? {
        guard let caret = drawnCaret else { return nil }
        let view = engine.view
        let inView = NSPoint(x: caret.midX, y: view.isFlipped ? caret.midY : view.bounds.height - caret.midY)
        return textView.characterIndexForInsertion(at: textView.convert(inView, from: view))
    }

    /// The share of the editor the selection covers, from 0 to 1.
    var selectionShare: Double {
        drawing().share { $0.alpha > 0 && Int($0.green) > Int($0.red) + 40 && Int($0.green) > Int($0.blue) + 40 }
    }

    /// The color and font the first character of `word` is drawn with.
    func style(of word: String) -> (color: NSColor, font: NSFont) {
        let offset = (text as NSString).range(of: word).location
        precondition(offset != NSNotFound, "no \(word) in the text")
        let attributes = textView.attributedSubstring(forProposedRange: NSRange(location: offset, length: 1), actualRange: nil)!.attributes(at: 0, effectiveRange: nil)
        return ((attributes[.foregroundColor] as? NSColor ?? .labelColor).usingColorSpace(.sRGB)!, attributes[.font] as! NSFont)
    }

    /// The font sizes the text is drawn with.
    var fontSizes: Set<CGFloat> {
        var sizes: Set<CGFloat> = []
        textView.textStorage!.enumerateAttribute(.font, in: NSRange(location: 0, length: engine.textLength)) { font, _, _ in
            if let font = font as? NSFont { sizes.insert(font.pointSize) }
        }
        return sizes
    }

    /// Lets the editor work (background styling) until `condition` holds, for up to 2 s.
    @discardableResult
    func wait(until condition: () -> Bool) -> Bool {
        let deadline = Date(timeIntervalSinceNow: 2)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        return condition()
    }

    // MARK: Markers

    static func parse(_ marked: String) -> (text: String, anchor: Int, head: Int) {
        var text = "", anchor: Int?, head: Int?
        for character in marked {
            switch character {
            case "|": head = (text as NSString).length
            case "^": anchor = (text as NSString).length
            default: text.append(character)
            }
        }
        let caret = head ?? 0
        return (text, anchor ?? caret, caret)
    }

    static func mark(_ text: String, anchor: Int, head: Int) -> String {
        let string = text as NSString
        var marks = [(head, "|")]
        if anchor != head { marks.append((anchor, "^")) }
        var result = string as String
        for (offset, mark) in marks.sorted(by: { $0.0 > $1.0 }) {
            result = (result as NSString).replacingCharacters(in: NSRange(location: offset, length: 0), with: mark)
        }
        return result
    }
}

/// Says it's the key window, as the editor draws its caret only in one.
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
}

struct Pixel: Equatable {
    var red, green, blue, alpha: UInt8

    init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) {
        (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
    }
}

/// A drawn image of the editor, read in points from its top-left corner.
struct Drawing {
    let rep: NSBitmapImageRep
    let size: NSSize

    private var scale: CGFloat { CGFloat(rep.pixelsWide) / size.width }

    /// Visits each pixel with its position in points.
    private func forEach(_ body: (Pixel, CGFloat, CGFloat) -> Void) {
        let rep = rep.converting(to: .sRGB, renderingIntent: .default) ?? rep
        guard let data = rep.bitmapData, rep.bitsPerSample == 8, rep.samplesPerPixel >= 3 else { return }
        let step = rep.bitsPerPixel / 8, row = rep.bytesPerRow, alpha = rep.hasAlpha
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                let p = data + y * row + x * step
                let pixel = Pixel(red: p[0], green: p[1], blue: p[2], alpha: alpha ? p[3] : 255)
                body(pixel, CGFloat(x) / scale, CGFloat(y) / scale)
            }
        }
    }

    /// The smallest rectangle around the pixels matching `matches`, in points.
    func bounds(_ matches: (Pixel) -> Bool) -> NSRect? {
        var minX = CGFloat.infinity, minY = CGFloat.infinity, maxX = -CGFloat.infinity, maxY = -CGFloat.infinity
        forEach { pixel, x, y in
            guard matches(pixel) else { return }
            (minX, minY, maxX, maxY) = (min(minX, x), min(minY, y), max(maxX, x), max(maxY, y))
        }
        guard minX.isFinite else { return nil }
        return NSRect(x: minX, y: minY, width: maxX - minX + 1 / scale, height: maxY - minY + 1 / scale)
    }

    /// The share of pixels matching `matches`, from 0 to 1.
    func share(_ matches: (Pixel) -> Bool) -> Double {
        var count = 0, total = 0
        forEach { pixel, _, _ in
            total += 1
            if matches(pixel) { count += 1 }
        }
        return total == 0 ? 0 : Double(count) / Double(total)
    }
}
