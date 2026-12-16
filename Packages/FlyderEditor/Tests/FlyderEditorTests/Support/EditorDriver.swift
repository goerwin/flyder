import AppKit
import OffscreenUI
@testable import FlyderEditor
import FlyderText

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
    private let host: OffscreenWindow
    private var window: NSWindow { host.window }
    private var textView: NSTextView { engine.view.documentView as! NSTextView }
    /// Drawn in a color nothing else uses, so it's easy to find.
    private static let caretColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)

    /// `wrapColumns`: makes the editor just wide enough for that many characters per line.
    convenience init(_ marked: String, width: CGFloat = 600, height: CGFloat = 400, wrap: Bool = true, wrapColumns: Int? = nil, highlighting: Highlighting = .plain, lineNumbers: Bool = false) {
        let (text, anchor, head) = Self.parse(marked)
        self.init(text: text, anchor: anchor, head: head, width: width, height: height, wrap: wrap, wrapColumns: wrapColumns, highlighting: highlighting, lineNumbers: lineNumbers)
    }

    /// For text that has the marker characters in it: the caret at `head` (and nil `anchor`: no selection).
    init(text: String, anchor: Int? = nil, head: Int, width: CGFloat = 600, height: CGFloat = 400, wrap: Bool = true, wrapColumns: Int? = nil, highlighting: Highlighting = .plain, lineNumbers: Bool = false) {
        host = OffscreenWindow(engine.view, width: width, height: height)
        var settings = EditorSettings()
        settings.wrap = wrap
        settings.caretColor = Self.caretColor
        settings.lineNumbers = lineNumbers
        engine.apply(settings)
        engine.highlighting = highlighting
        if let wrapColumns { fit(columns: wrapColumns) }
        let anchor = anchor ?? head
        engine.text = text
        engine.focus()
        (textView as! EditorTextView).pasteboard = NSPasteboard.withUniqueName()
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
    func press(_ shortcut: String) { host.press(shortcut) }
    func press(_ shortcut: String, times count: Int) { host.press(shortcut, times: count) }
    func type(_ text: String) { host.type(text) }
    /// Runs a command the way its menu item does.
    func choose(_ action: Selector) { host.choose(action) }

    func choose(_ action: Selector, times count: Int) {
        for _ in 0..<count { choose(action) }
    }

    /// Whether the menu item for `action` is on.
    func isEnabled(_ action: Selector) -> Bool {
        textView.validateUserInterfaceItem(NSMenuItem(title: "", action: action, keyEquivalent: ""))
    }

    func undo() { choose(Selector(("undo:"))) }
    func redo() { choose(Selector(("redo:"))) }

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
        host.click(textView.convert(point, from: nil), in: textView, count: count, dragTo: target.map { textView.convert($0, from: nil) }, modifiers: shift ? .shift : [])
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
    func drawing() -> Drawing { host.drawing(of: engine.view) }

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
    func wait(until condition: () -> Bool) -> Bool { host.wait(until: condition) }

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
