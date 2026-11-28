import AppKit
import FlyderCore

/// `NSTextView` (TextKit 2) engine.
/// Never read `textView.layoutManager`: on macOS 26+ it silently switches the view to TextKit 1.
@MainActor
final class TextViewEngine: NSObject, EditorEngine, NSTextViewDelegate {
    /// Wrapped text stays in a centered column of this many characters on wide windows.
    static let columnCharacters: CGFloat = 80
    static let minSideInset: CGFloat = 32

    private let scrollView: NSScrollView
    private let textView: EditorTextView
    var onTextChange: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    /// Plain text attributes, set in `configure`.
    private var baseAttributes: [NSAttributedString.Key: Any] = [:]
    private var styler: MarkdownStyler?
    private var config = EditorConfig()
    private var columnWidth: CGFloat = 720

    override init() {
        scrollView = EditorTextView.scrollableTextView()
        textView = scrollView.documentView as! EditorTextView
        super.init()
        configure()
        textView.delegate = self
        textView.trackLines()
        textView.onGutterWidthChange = { [weak self] in self?.updateColumnInset() }
        scrollView.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateColumnInset),
            name: NSView.frameDidChangeNotification, object: scrollView.contentView
        )
        updateColumnInset()
    }

    var view: NSView { scrollView }

    var text: String {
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

    var selection: Int {
        get { textView.selectedRange().location }
        set {
            let location = min(max(newValue, 0), (textView.string as NSString).length)
            textView.setSelectedRange(NSRange(location: location, length: 0))
        }
    }

    var scrollY: Double {
        get { scrollView.contentView.bounds.origin.y }
        set {
            scrollView.layoutSubtreeIfNeeded()
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: newValue))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    func focus() {
        textView.window?.makeFirstResponder(textView)
    }

    var highlightsMarkdown: Bool {
        get { styler != nil }
        set {
            guard newValue != (styler != nil), let storage = textView.textStorage else { return }
            if newValue {
                styler = MarkdownStyler(storage: storage, base: baseAttributes)
                styler?.styleAll()
            } else {
                styler?.stop()
                styler = nil
            }
        }
    }

    var selectedText: String {
        (textView.string as NSString).substring(with: textView.selectedRange())
    }

    func reveal(_ range: NSRange) {
        guard NSMaxRange(range) <= (textView.string as NSString).length else { return }
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        textView.showFindIndicator(for: range)
    }

    func textDidChange(_ notification: Notification) {
        onTextChange?()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        onSelectionChange?()
    }

    var cursor: CursorPosition {
        guard let text = textView.textStorage?.mutableString else { return CursorPosition(line: 1, column: 1) }
        let range = textView.selectedRange()
        let index = textView.lineIndex
        return CursorPosition(
            line: index.line(at: range.location),
            column: index.column(at: range.location, in: text),
            selected: range.length == 0 ? 0 : text.substring(with: range).count
        )
    }

    func apply(_ config: EditorConfig) {
        self.config = config
        let size = CGFloat(config.fontSize)
        let font = config.fontFamily.flatMap { NSFont(name: $0, size: size) } ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        let space = (" " as NSString).size(withAttributes: [.font: font]).width
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.4
        paragraph.tabStops = []
        paragraph.defaultTabInterval = space * CGFloat(config.tabWidth)
        baseAttributes = [.font: font, .paragraphStyle: paragraph, .foregroundColor: NSColor.labelColor]
        textView.font = font
        textView.lineNumberFont = .monospacedDigitSystemFont(ofSize: (size * 0.85).rounded(), weight: .regular)
        textView.showsLineNumbers = config.lineNumbers
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = baseAttributes
        columnWidth = (space * Self.columnCharacters).rounded()
        applyWrap(config.wrap)
        // Restyle the current text with the new font.
        if let storage = textView.textStorage, storage.length > 0 {
            styler?.isPaused = true
            storage.setAttributes(baseAttributes, range: NSRange(location: 0, length: storage.length))
            styler?.isPaused = false
        }
        if styler != nil {
            highlightsMarkdown = false
            highlightsMarkdown = true
        }
        updateColumnInset()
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

    @objc private func updateColumnInset() {
        // Unwrapped lines run long, so they start at the left instead of in a column.
        let minSide = max(Self.minSideInset, textView.gutterWidth + 12)
        let side = config.wrap ? max(minSide, (scrollView.contentSize.width - columnWidth) / 2) : minSide
        textView.textContainerInset = NSSize(width: side.rounded(), height: 8)
        textView.layoutGutter()
    }

    private func configure() {
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        // Transparent so the window's translucent background shows through.
        scrollView.drawsBackground = false
        textView.drawsBackground = false
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false

        apply(config)
        textView.textColor = .labelColor
        textView.insertionPointColor = .controlAccentColor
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
    }
}
