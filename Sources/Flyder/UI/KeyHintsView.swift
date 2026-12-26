import AppKit

/// A thin row below a list that shows what its keys do, like "Space Preview".
@MainActor
final class KeyHintsView: NSView {
    init(_ hints: [(keys: [String], action: String)]) {
        super.init(frame: .zero)
        let row = NSStackView(views: hints.map { hint in
            let action = NSTextField(labelWithString: hint.action)
            action.font = .systemFont(ofSize: Zoom.text(11))
            action.textColor = Colors.secondaryText
            let group = NSStackView(views: hint.keys.map { BadgeView($0, cornerRadius: Zoom.size(4)) } + [action])
            group.spacing = Zoom.size(3)
            return group
        })
        row.spacing = Zoom.size(14)
        let line = HairlineView()
        for view in [row, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Zoom.size(34) + 1),
            line.topAnchor.constraint(equalTo: topAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(14)),
            // Between the line and the bottom edge.
            row.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 0.5)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
