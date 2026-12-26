import AppKit
import FlyderText

/// `NSTextView` (TextKit 2) engine.
/// Never read `textView.layoutManager`: on macOS 26+ it silently switches the view to TextKit 1.
@MainActor
public final class TextViewEngine: NSObject, EditorEngine, NSTextViewDelegate {
    private let scrollView: NSScrollView
    private let textView: EditorTextView
    public var onTextChange: (() -> Void)?
    public var onSelectionChange: (() -> Void)?
    /// Plain text attributes, set in `configure`.
    private var baseAttributes: [NSAttributedString.Key: Any] = [:]
    private var styler: SyntaxStyler?
    private var settings = EditorSettings()
    private let theme: EditorTheme

    public init(theme: EditorTheme = EditorTheme()) {
        scrollView = EditorTextView.scrollableTextView()
        textView = scrollView.documentView as! EditorTextView
        textView.theme = theme
        self.theme = theme
        super.init()
        configure()
        textView.delegate = self
        textView.trackLines()
        textView.onGutterWidthChange = { [weak self] in self?.updateInset() }
        updateInset()
    }

    public var view: NSScrollView { scrollView }

    public var text: String {
        get { textView.string }
        set {
            // The whole text is styled later, in the background (first-frame rule).
            styler?.isPaused = true
            textView.string = newValue
            textView.textStorage?.setAttributes(baseAttributes, range: NSRange(location: 0, length: (newValue as NSString).length))
            styler?.isPaused = false
            textView.typingAttributes = baseAttributes
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.undoManager?.removeAllActions()
            styler?.styleAll()
        }
    }

    public var textLength: Int { textView.textStorage?.length ?? 0 }

    public func breakUndoCoalescing() { textView.breakUndoCoalescing() }

    public func replaceAll(with text: String) {
        let range = NSRange(location: 0, length: textLength)
        textView.breakUndoCoalescing()
        guard textView.shouldChangeText(in: range, replacementString: text) else { return }
        textView.replaceCharacters(in: range, with: text)
        textView.didChangeText()
        textView.breakUndoCoalescing()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
    }

    public var selection: Int {
        get { textView.selectedRange().location }
        set {
            let location = min(max(newValue, 0), (textView.string as NSString).length)
            textView.setSelectedRange(NSRange(location: location, length: 0))
        }
    }

    public var scrollY: Double {
        get { scrollView.contentView.bounds.origin.y }
        set {
            scrollView.layoutSubtreeIfNeeded()
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: newValue))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    public func focus() {
        textView.window?.makeFirstResponder(textView)
    }

    /// Changing it restyles the whole text (Markdown also has its own default tab width):
    /// set it before the text when you can.
    public var highlighting = Highlighting.plain {
        didSet { if highlighting != oldValue { apply(settings) } }
    }

    public var selectedText: String {
        (textView.string as NSString).substring(with: textView.selectedRange())
    }

    public func reveal(line: Int, characters: Range<Int>) {
        guard let text = textView.textStorage?.mutableString,
              let range = textView.lineIndex.range(line: line, characters: characters, in: text) else { return }
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        textView.showFindIndicator(for: range)
    }

    public func textDidChange(_ notification: Notification) {
        onTextChange?()
    }

    public func textViewDidChangeSelection(_ notification: Notification) {
        findSession.selectionDidChange()
        onSelectionChange?()
    }

    // MARK: Find and replace (F21)

    private lazy var findSession = FindSession(textView: textView)
    public var findStatus: FindStatus { findSession.status }
    public var onFindChange: (() -> Void)? {
        get { findSession.onChange }
        set { findSession.onChange = newValue }
    }

    public func find(_ query: FindQuery?, jump: Bool) { findSession.find(query, jump: jump) }
    public func selectMatch(_ direction: FindDirection) { findSession.selectMatch(direction) }
    public func replaceMatch(with replacement: String) { findSession.replaceMatch(with: replacement) }
    @discardableResult
    public func replaceAllMatches(with replacement: String) -> Int { findSession.replaceAll(with: replacement) }

    public var cursor: CursorPosition {
        let range = textView.selectedRange()
        let index = textView.lineIndex
        return CursorPosition(line: index.line(at: range.location), column: index.column(at: range.location), selected: range.length)
    }

    public func apply(_ settings: EditorSettings) {
        self.settings = settings
        let size = CGFloat(settings.fontSize)
        let font = settings.fontFamily.flatMap { NSFont(name: $0, size: size) } ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        let space = (" " as NSString).size(withAttributes: [.font: font]).width
        // Every line, empty or not, gets the same height. TextKit puts the extra space above
        // the text, so the text view draws the text raised to the middle of its line, where
        // the caret and selection are. (`lineSpacing` would instead lay out empty lines
        // differently.)
        let naturalHeight = NSLayoutManager().defaultLineHeight(for: font)
        let lineHeight = (naturalHeight * 1.4).rounded()
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        textView.textLift = ((lineHeight - naturalHeight) / 2).rounded()
        // A tab is as wide as an indent, like Cursor's tabSize.
        let tabWidth = settings.tabWidth(markdown: highlighting == .markdown)
        paragraph.tabStops = []
        paragraph.defaultTabInterval = space * CGFloat(tabWidth)
        baseAttributes = [.font: font, .paragraphStyle: paragraph, .foregroundColor: NSColor.labelColor]
        textView.font = font
        textView.lineNumberFont = .monospacedDigitSystemFont(ofSize: (size * 0.85).rounded(), weight: .regular)
        textView.showsLineNumbers = settings.lineNumbers
        textView.caretColor = settings.caretColor ?? theme.accent
        textView.caretWidth = CGFloat(settings.caretWidth)
        textView.scale = CGFloat(settings.scale)
        textView.tabWidth = tabWidth
        textView.isMarkdown = highlighting == .markdown
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = baseAttributes
        applyWrap(settings.wrap)
        // Restyle the current text with the new font, and its highlighting with it.
        styler?.stop()
        styler = nil
        if let storage = textView.textStorage {
            if storage.length > 0 { storage.setAttributes(baseAttributes, range: NSRange(location: 0, length: storage.length)) }
            if highlighting != .plain {
                styler = SyntaxStyler(storage: storage, highlighting: highlighting, base: baseAttributes, theme: theme)
                styler?.styleAll()
            }
        }
        updateInset()
    }

    private func applyWrap(_ wrap: Bool) {
        guard let container = textView.textContainer else { return }
        let unlimited = CGFloat.greatestFiniteMagnitude
        textView.isHorizontallyResizable = !wrap
        scrollView.hasHorizontalScroller = !wrap
        container.widthTracksTextView = wrap
        textView.maxSize = NSSize(width: unlimited, height: unlimited)
        container.size = NSSize(width: wrap ? scrollView.contentSize.width : unlimited, height: unlimited)
        if wrap { textView.setFrameSize(NSSize(width: scrollView.contentSize.width, height: textView.frame.height)) }
    }

    /// The same space between the text and all four edges (see `EditorTextView.textContainerOrigin`).
    private func updateInset() {
        // The container is the view's width less twice the inset's width: the left side
        // (inset and line numbers) and the right side (inset) add up to that.
        // TextKit puts a line's extra height inside it, so the top and bottom insets leave
        // that part out.
        textView.textContainerInset = NSSize(
            width: textView.edgeInset + textView.gutterWidth / 2,
            height: textView.edgeInset - textView.textLift
        )
        textView.layoutGutter()
    }

    private func configure() {
        textView.isRichText = false
        textView.importsGraphics = false
        // The text starts right at the inset, with no extra padding.
        textView.textContainer?.lineFragmentPadding = 0
        textView.allowsUndo = true
        // Transparent so the window's translucent background shows through.
        scrollView.drawsBackground = false
        textView.drawsBackground = false
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false

        apply(settings)
        textView.textColor = .labelColor
        // EditorTextView draws the caret itself, in the configured color and width.
        textView.insertionPointColor = .clear
        // EditorTextView draws the selection itself, behind the characters only.
        textView.selectedTextAttributes = [.backgroundColor: NSColor.clear]
        // No spellcheck or substitutions: they cost typing speed and alter plain text.
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.smartInsertDeleteEnabled = false
        // Writing Tools scans the whole selection on every selection change (seconds for a
        // select-all in a big file).
        textView.writingToolsBehavior = .none
        textView.setAccessibilityLabel("Editor")
    }
}
