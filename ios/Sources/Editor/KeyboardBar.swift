import UIKit

/// The buttons above the keyboard: undo and redo at the left, "Hide Keyboard" at the right.
final class KeyboardBar: UIInputView {
    enum Action {
        case undo, redo, hideKeyboard

        var label: String {
            switch self {
            case .undo: "Undo"
            case .redo: "Redo"
            case .hideKeyboard: "Hide Keyboard"
            }
        }

        var symbol: String {
            switch self {
            case .undo: "arrow.uturn.backward"
            case .redo: "arrow.uturn.forward"
            case .hideKeyboard: "keyboard.chevron.compact.down"
            }
        }
    }

    init(perform: @escaping (Action) -> Void) {
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: 48), inputViewStyle: .keyboard)
        translatesAutoresizingMaskIntoConstraints = false
        allowsSelfSizing = true
        /// Space from the screen's edge to the first and last icons. It's inside their
        /// buttons, so a tap at the very edge still counts.
        let edge: CGFloat = 20
        func button(_ action: Action, leading: CGFloat = 12, trailing: CGFloat = 12) -> UIButton {
            var configuration = UIButton.Configuration.plain()
            configuration.image = UIImage(systemName: action.symbol)
            configuration.baseForegroundColor = .label
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: leading, bottom: 0, trailing: trailing)
            let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in perform(action) })
            button.accessibilityLabel = action.label
            return button
        }
        let undo = button(.undo, leading: edge)
        let redo = button(.redo)
        // The keyboard symbol has 1 pt more blank space at its side than the undo arrow.
        let hide = button(.hideKeyboard, trailing: edge - 1)
        for view in [undo, redo, hide] {
            addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            undo.leadingAnchor.constraint(equalTo: leadingAnchor),
            redo.leadingAnchor.constraint(equalTo: undo.trailingAnchor),
            hide.trailingAnchor.constraint(equalTo: trailingAnchor),
        ] + [undo, redo, hide].flatMap {
            [
                $0.heightAnchor.constraint(equalToConstant: 48),
                $0.topAnchor.constraint(equalTo: topAnchor),
                // Above the home indicator when a hardware keyboard hides the software one.
                $0.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
            ]
        })
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
