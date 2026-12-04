import UIKit

/// The buttons above the keyboard. They scroll sideways; "Hide keyboard" stays at the right.
final class KeyboardBar: UIInputView {
    enum Action: CaseIterable {
        case undo, redo, outdent, indent, heading, list, checkbox, code, link, hideKeyboard

        var label: String {
            switch self {
            case .undo: "Undo"
            case .redo: "Redo"
            case .outdent: "Outdent"
            case .indent: "Indent"
            case .heading: "Heading"
            case .list: "List"
            case .checkbox: "Checkbox"
            case .code: "Code"
            case .link: "Link"
            case .hideKeyboard: "Hide Keyboard"
            }
        }

        var symbol: String {
            switch self {
            case .undo: "arrow.uturn.backward"
            case .redo: "arrow.uturn.forward"
            case .outdent: "decrease.indent"
            case .indent: "increase.indent"
            case .heading: "number"
            case .list: "list.bullet"
            case .checkbox: "checkmark.square"
            case .code: "chevron.left.forwardslash.chevron.right"
            case .link: "link"
            case .hideKeyboard: "keyboard.chevron.compact.down"
            }
        }
    }

    init(perform: @escaping (Action) -> Void) {
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: 48), inputViewStyle: .keyboard)
        translatesAutoresizingMaskIntoConstraints = false
        allowsSelfSizing = true
        func button(_ action: Action) -> UIButton {
            var configuration = UIButton.Configuration.plain()
            configuration.image = UIImage(systemName: action.symbol)
            configuration.baseForegroundColor = .label
            let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in perform(action) })
            button.accessibilityLabel = action.label
            button.widthAnchor.constraint(equalToConstant: 44).isActive = true
            return button
        }
        let editing = UIStackView(arrangedSubviews: Action.allCases.filter { $0 != .hideKeyboard }.map(button))
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.addSubview(editing)
        let hide = button(.hideKeyboard)
        for view in [scroll, hide] {
            addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        editing.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            // Above the home indicator when a hardware keyboard hides the software one.
            scroll.heightAnchor.constraint(equalToConstant: 48),
            scroll.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.trailingAnchor.constraint(equalTo: hide.leadingAnchor),
            hide.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            hide.topAnchor.constraint(equalTo: scroll.topAnchor),
            hide.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            editing.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            editing.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            editing.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            editing.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            editing.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
