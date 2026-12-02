import AppKit

/// Shown in a tab while its file is read in the background (a file kept only in iCloud
/// downloads first). The text appears only after a moment, so quick reads don't flash it.
@MainActor
final class LoadingView: NSView {
    static let delay: Duration = .milliseconds(150)

    private let label = NSTextField(labelWithString: "Loading...")
    private var reveal: Task<Void, Never>?

    init() {
        super.init(frame: .zero)
        label.font = .systemFont(ofSize: Zoom.text(13))
        label.textColor = Colors.secondaryText
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    /// Starts hidden each time it's put in a window, and shows the text after `delay`.
    override func viewDidMoveToWindow() {
        reveal?.cancel()
        label.isHidden = true
        guard window != nil else { return }
        reveal = Task { [weak self] in
            try? await Task.sleep(for: Self.delay)
            guard !Task.isCancelled else { return }
            self?.label.isHidden = false
        }
    }
}
