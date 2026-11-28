import AppKit

/// `NSTextView` (TextKit 2) engine.
/// Never read `textView.layoutManager`: on macOS 26+ it silently switches the view to TextKit 1.
@MainActor
final class TextViewEngine: NSObject, EditorEngine, NSTextViewDelegate {
    private let scrollView: NSScrollView
    private let textView: NSTextView
    var onTextChange: (() -> Void)?

    override init() {
        scrollView = NSTextView.scrollableTextView()
        textView = scrollView.documentView as! NSTextView
        super.init()
        configure()
        textView.delegate = self
    }

    var view: NSView { scrollView }

    var text: String {
        get { textView.string }
        set {
            textView.string = newValue
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.undoManager?.removeAllActions()
        }
    }

    func focus() {
        textView.window?.makeFirstResponder(textView)
    }

    func textDidChange(_ notification: Notification) {
        onTextChange?()
    }

    private func configure() {
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textContainerInset = NSSize(width: 8, height: 8)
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
