import AppKit
import FlyderCore

/// Shown in a tab for a file Flyder can't edit (an image, a PDF, any binary or non-UTF-8 file),
/// instead of an error. The file is never read again, saved or reloaded.
@MainActor
final class UnsupportedFileView: NSView {
    private let path: String

    init(path: String) {
        self.path = path
        super.init(frame: .zero)

        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: path))
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true

        let name = NSTextField(labelWithString: (path as NSString).lastPathComponent)
        name.font = .systemFont(ofSize: 13, weight: .semibold)
        name.lineBreakMode = .byTruncatingMiddle
        let message = NSTextField(labelWithString: "No preview available")
        message.font = .systemFont(ofSize: 13)
        message.textColor = Colors.secondaryText
        let open = NSButton(title: "Open in Default App", target: self, action: #selector(openInDefaultApp(_:)))

        let stack = NSStackView(views: [icon, name, message, open])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        stack.setCustomSpacing(14, after: icon)
        stack.setCustomSpacing(16, after: message)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
            name.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -40)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }

    @objc private func openInDefaultApp(_ sender: Any?) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    /// Whether `path` is a file Flyder can't edit as text. Memory-mapped, so a big binary
    /// is only read as far as the check needs.
    static func isUnsupported(_ path: String) -> Bool {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else { return false }
        do {
            _ = try TextFile(decoding: data)
            return false
        } catch {
            return true
        }
    }
}
