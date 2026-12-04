import FlyderText
import UIKit

/// Edits a `DocumentSession` in a TextKit 2 text view, colored like the Mac app (F19).
final class EditorViewController: UIViewController, UITextViewDelegate {
    private let document: DocumentSession
    private let highlighting: Highlighting
    private let textView = EditorTextView(usingTextLayoutManager: true)
    private var styler: SyntaxStyler?
    /// While a `TextEdit` is applied, so its own changes aren't handled again.
    private var isApplyingEdit = false

    init(document: DocumentSession) {
        self.document = document
        let highlighting = Highlighting(pathExtension: (document.path as NSString).pathExtension)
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

    private func setUpTextView() {
        let font = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label]
        textView.font = font
        textView.textColor = .label
        textView.typingAttributes = base
        textView.text = document.text
        textView.delegate = self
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
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 24, right: 12)
        textView.inputAccessoryView = KeyboardBar { [weak self] in self?.perform($0) }

        if highlighting != .plain {
            styler = SyntaxStyler(storage: textView.textStorage, highlighting: highlighting, base: base, theme: EditorTheme())
            styler?.styleAll()
        }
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

private final class EditorTextView: UITextView {
    /// A tap in the empty space under the text puts the caret at the end, not at the start.
    override func closestPosition(to point: CGPoint) -> UITextPosition? {
        return point.y > caretRect(for: endOfDocument).maxY ? endOfDocument : super.closestPosition(to: point)
    }
}
