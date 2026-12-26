import AppKit

/// The search field of Cmd+F and Cmd+Shift+F: the text to look for, and the Match Case, Whole
/// Word and Regular Expression options inside it, like VS Code.
@MainActor
final class SearchField: NSView {
    struct Query: Equatable {
        var text = ""
        var caseSensitive = false
        var wholeWord = false
        var regex = false
    }

    /// The text or an option changed.
    var onChange: (() -> Void)?
    var onCommand: ((Selector) -> Bool)? {
        get { input.onCommand }
        set { input.onCommand = newValue }
    }

    private let input: InputField
    private let caseButton = FlatButton.toggle("Aa", label: "Match Case")
    private let wordButton = FlatButton.toggle("ab", label: "Match Whole Word")
    private let regexButton = FlatButton.toggle(".*", label: "Use Regular Expression")

    init(label: String) {
        let buttons = [caseButton, wordButton, regexButton]
        input = InputField(label: label, buttons: buttons)
        super.init(frame: .zero)
        input.onChange = { [weak self] in self?.onChange?() }
        for button in buttons { button.onPress = { [weak self] in self?.onChange?() } }
        input.translatesAutoresizingMaskIntoConstraints = false
        addSubview(input)
        NSLayoutConstraint.activate([
            input.topAnchor.constraint(equalTo: topAnchor),
            input.bottomAnchor.constraint(equalTo: bottomAnchor),
            input.leadingAnchor.constraint(equalTo: leadingAnchor),
            input.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var query: Query {
        Query(text: input.text, caseSensitive: caseButton.state == .on, wholeWord: wordButton.state == .on, regex: regexButton.state == .on)
    }

    var hasKeyboard: Bool { input.hasKeyboard }

    /// Looks for `selection` (text selected in the editor) from now on. Nothing selected, or
    /// several lines, keeps the current text.
    func fill(with selection: String) {
        guard !selection.isEmpty, !selection.contains("\n") else { return }
        input.text = regexButton.state == .on ? NSRegularExpression.escapedPattern(for: selection) : selection
    }

    func focus() { input.focus() }
}
