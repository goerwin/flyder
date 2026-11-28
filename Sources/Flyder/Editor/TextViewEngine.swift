import AppKit

/// `NSTextView` (TextKit 2) engine.
/// Never read `textView.layoutManager`: on macOS 26+ it silently switches the view to TextKit 1.
@MainActor
final class TextViewEngine: NSObject, EditorEngine, NSTextViewDelegate {
    /// Text stays in a centered column of about 80 characters on wide windows.
    static let columnWidth: CGFloat = 720
    static let minSideInset: CGFloat = 32

    private let scrollView: NSScrollView
    private let textView: NSTextView
    var onTextChange: (() -> Void)?
    /// Plain text attributes, set in `configure`.
    private var baseAttributes: [NSAttributedString.Key: Any] = [:]
    private var styler: MarkdownStyler?

    override init() {
        scrollView = EditorTextView.scrollableTextView()
        textView = scrollView.documentView as! NSTextView
        super.init()
        configure()
        textView.delegate = self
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

    @objc private func updateColumnInset() {
        let side = max(Self.minSideInset, (scrollView.contentSize.width - Self.columnWidth) / 2)
        textView.textContainerInset = NSSize(width: side.rounded(), height: 8)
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

        let font = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.4
        textView.font = font
        textView.defaultParagraphStyle = paragraph
        baseAttributes = [.font: font, .paragraphStyle: paragraph, .foregroundColor: NSColor.labelColor]
        textView.typingAttributes = baseAttributes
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
