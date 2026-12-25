import FlyderText
import UIKit

/// Edits a `DocumentSession` in a TextKit 2 text view, colored like the Mac app (F19).
final class EditorViewController: UIViewController, UITextViewDelegate {
    private let document: DocumentSession
    private let highlighting: Highlighting
    /// Where to start; see `FolderModel.OpenFile`.
    private let start: (caret: Int, scroll: Double, startsTyping: Bool)
    private var hasRestored = false
    private var shownReplacements = 0
    /// The caret or scroll moved.
    var onMove: ((_ caret: Int, _ scroll: Double) -> Void)?
    private let textView = EditorTextView(usingTextLayoutManager: true)
    private var styler: SyntaxStyler?
    /// While a `TextEdit` is applied, so its own changes aren't handled again.
    private var isApplyingEdit = false

    init(document: DocumentSession, caret: Int = 0, scroll: Double = 0, startsTyping: Bool = false) {
        self.document = document
        start = (caret, scroll, startsTyping)
        let highlighting = Highlighting(fileName: (document.path as NSString).lastPathComponent)
        self.highlighting = document.text.utf16.count > Highlighting.sizeLimit ? .plain : highlighting
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setUpTextView()
        view.addSubview(textView)
        textView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.topAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])
    }

    /// Back where you were: once the text is laid out, the saved scroll and caret.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !hasRestored, textView.bounds.height > 0 else { return }
        hasRestored = true
        let length = textView.textStorage.length
        textView.selectedRange = NSRange(location: min(start.caret, length), length: 0)
        if start.scroll > 0, let layout = textView.textLayoutManager {
            layout.ensureLayout(for: layout.documentRange)
            let maxY = max(textView.contentSize.height + textView.adjustedContentInset.bottom - textView.bounds.height, -textView.adjustedContentInset.top)
            textView.contentOffset.y = min(start.scroll, maxY)
        }
        if start.startsTyping { textView.becomeFirstResponder() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        LaunchTiming.textShown()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        reportMove()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        reportMove()
    }

    private func reportMove() {
        guard hasRestored else { return }
        onMove?(textView.selectedRange.location, textView.contentOffset.y)
    }

    private func setUpTextView() {
        let font = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
        // Lines a whole number of pixels tall, so every line starts on a pixel: code block
        // bands, drawn line by line, then meet without a faint seam.
        let pixel = 1 / (view.window?.screen.scale ?? traitCollection.displayScale)
        let lines = NSMutableParagraphStyle()
        lines.minimumLineHeight = (font.lineHeight / pixel).rounded(.up) * pixel
        lines.maximumLineHeight = lines.minimumLineHeight
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label, .paragraphStyle: lines]
        textView.font = font
        textView.textColor = .label
        textView.attributedText = NSAttributedString(string: document.text, attributes: base)
        textView.typingAttributes = base
        textView.delegate = self
        textView.textLayoutManager?.delegate = self
        textView.accessibilityLabel = "Text"
        // Like the Mac app (F24): what you type is what's saved.
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.spellCheckingType = .no
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.inlinePredictionType = .no
        textView.keyboardDismissMode = .interactive
        textView.alwaysBounceVertical = true
        // The bottom leaves room for the workspace's buttons, so the last line can scroll above them.
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 80, right: 12)
        textView.inputAccessoryView = KeyboardBar { [weak self] in self?.perform($0) }

        shownReplacements = document.replacements
        trackChanges { [weak self] in self?.showReplacement() }
        if highlighting != .plain {
            styler = SyntaxStyler(storage: textView.textStorage, highlighting: highlighting, base: base, theme: EditorTheme(secondaryText: .quiet))
            styler?.styleAll()
        }
    }

    /// The document's text was replaced (a restored version, a voice note): shown as one
    /// undoable change of only the part that differs, so the caret stays in its text.
    private func showReplacement() {
        guard document.replacements != shownReplacements else { return }
        shownReplacements = document.replacements
        let change = TextChange(from: textView.text ?? "", to: document.text)
        apply(TextEdit(range: change.range, text: change.text, selection: NSRange(location: change.moved(textView.selectedRange.location), length: 0)))
    }

    // MARK: Typing

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard !isApplyingEdit, text == "\n", textView.markedTextRange == nil else { return true }
        // Return keeps the indentation, and continues Markdown lists and quotes (F35).
        apply(Newline.edit(range, in: textView.textStorage.mutableString, markdown: highlighting == .markdown))
        return false
    }

    func textViewDidChange(_ textView: UITextView) {
        document.edit(textView.text)
    }

    /// Replaces text as one undo step, then selects `edit.selection`.
    private func apply(_ edit: TextEdit?) {
        guard let edit,
              let start = textView.position(from: textView.beginningOfDocument, offset: edit.range.location),
              let end = textView.position(from: start, offset: edit.range.length),
              let range = textView.textRange(from: start, to: end) else { return }
        isApplyingEdit = true
        textView.replace(range, withText: edit.text)
        isApplyingEdit = false
        textView.selectedRange = edit.selection
        document.edit(textView.text)
    }

    // MARK: Keyboard bar

    private func perform(_ action: KeyboardBar.Action) {
        let selection = textView.selectedRange
        let text = textView.text ?? ""
        switch action {
        case .undo: textView.undoManager?.undo()
        case .redo: textView.undoManager?.redo()
        case .indent: apply(LineEdits.indent(selection, in: text, unit: indentation.unit))
        case .outdent: apply(LineEdits.outdent(selection, in: text, tabWidth: indentation.size))
        case .heading: apply(MarkdownEdits.heading(selection, in: text))
        case .list: apply(MarkdownEdits.list(selection, in: text))
        case .checkbox: apply(MarkdownEdits.checkbox(selection, in: text))
        case .code: apply(MarkdownEdits.code(selection, in: text))
        case .link: apply(MarkdownEdits.link(selection, in: text))
        case .hideKeyboard: textView.resignFirstResponder()
        }
    }

    /// The file's own indentation (tabs, or the most common number of spaces); 2 spaces by default.
    private var indentation: Indentation {
        LineEdits.indentation(in: textView.textStorage.mutableString, defaultSize: 2)
    }
}

/// Code blocks get a band behind them and quotes a bar beside them, like on the Mac (F19).
extension EditorViewController: @MainActor NSTextLayoutManagerDelegate {
    func textLayoutManager(_ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: NSTextLocation, in textElement: NSTextElement) -> NSTextLayoutFragment {
        BlockLayoutFragment(for: textElement)
    }
}

private final class EditorTextView: UITextView {
    /// A tap in the empty space under the text puts the caret at the end, not at the start.
    override func closestPosition(to point: CGPoint) -> UITextPosition? {
        return point.y > caretRect(for: endOfDocument).maxY ? endOfDocument : super.closestPosition(to: point)
    }
}
