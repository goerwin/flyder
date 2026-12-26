import AppKit
import FlyderText

/// A text editor, as the host app sees it. Kept thin so another engine (e.g. STTextView)
/// can be added by implementing only this protocol. `TextViewEngine` is the one in use.
@MainActor
public protocol EditorEngine: AnyObject {
    /// The editor to put on screen. The host may style its scrollers.
    var view: NSScrollView { get }
    var text: String { get set }
    /// UTF-16 length of `text`, without copying it.
    var textLength: Int { get }
    /// Starts a new undo step, so typing before and after this point undoes separately.
    func breakUndoCoalescing()
    /// Replaces the whole text as one edit (unlike setting `text`): undo brings the old text
    /// back, and `onTextChange` is called.
    func replaceAll(with text: String)
    /// Called after the user changes the text (not when `text` is set).
    var onTextChange: (() -> Void)? { get set }
    /// Cursor position (UTF-16 offset), saved in the session.
    var selection: Int { get set }
    var scrollY: Double { get set }
    /// The selected text, or "" when nothing is selected.
    var selectedText: String { get }
    /// Line, column and selection size, for the status bar (F24).
    var cursor: CursorPosition { get }
    /// Called when the cursor moves or the selection changes.
    var onSelectionChange: (() -> Void)? { get set }
    /// Colors Markdown or JSON (F19), or plain monospaced text.
    var highlighting: Highlighting { get set }
    /// Font, size, wrap, tab width and caret (F32).
    func apply(_ settings: EditorSettings)
    func focus()
    /// Selects `characters` on 1-based `line` (past the end: the last line), scrolls it into
    /// view and briefly highlights it. `characters` counts characters, like search matches.
    func reveal(line: Int, characters: Range<Int>)

    // MARK: Find and replace (F21)

    /// Highlights the matches of `query` and keeps them up to date while the text changes. Nil stops.
    /// - Parameter jump: also selects the first match from where the cursor was when the search
    ///   began, for searching while the query is typed.
    func find(_ query: FindQuery?, jump: Bool)
    var findStatus: FindStatus { get }
    /// Called when `findStatus` changes.
    var onFindChange: (() -> Void)? { get set }
    /// Goes to the next or previous match from the cursor, around the ends of the text.
    func selectMatch(_ direction: FindDirection)
    /// Replaces the selected match and goes to the next one; with none selected, only goes to it.
    /// In a regular expression search, "$1" is the first group's text and "\n" a line break.
    func replaceMatch(with replacement: String)
    /// Replaces every match as one undo step. Returns how many.
    @discardableResult
    func replaceAllMatches(with replacement: String) -> Int
}

public enum FindDirection: Sendable {
    case next, previous
}

/// What a search found.
public struct FindStatus: Equatable, Sendable {
    public var count = 0
    /// Which match is selected (from 1), if one is.
    public var current: Int?
    /// The search stopped early: there may be more.
    public var isLimited = false
    /// The query isn't a valid regular expression.
    public var isInvalid = false

    public init(count: Int = 0, current: Int? = nil, isLimited: Bool = false, isInvalid: Bool = false) {
        self.count = count
        self.current = current
        self.isLimited = isLimited
        self.isInvalid = isInvalid
    }
}
