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
        icon.widthAnchor.constraint(equalToConstant: Zoom.size(64)).isActive = true
        icon.heightAnchor.constraint(equalToConstant: Zoom.size(64)).isActive = true

        let name = NSTextField(labelWithString: (path as NSString).lastPathComponent)
        name.font = .systemFont(ofSize: Zoom.text(13), weight: .semibold)
        name.lineBreakMode = .byTruncatingMiddle
        let message = NSTextField(labelWithString: "No preview available")
        message.font = .systemFont(ofSize: Zoom.text(13))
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
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Zoom.size(20)),
            name.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: Zoom.size(-40))
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }

    @objc private func openInDefaultApp(_ sender: Any?) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    /// Whether `path` is a file Flyder can't edit as text. A binary file is caught from its
    /// start, without reading all of it. (Not memory-mapped: mapping a file in iCloud Drive
    /// can block for a second.)
    static func isUnsupported(_ path: String) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        guard let start = try? handle.read(upToCount: TextFile.binaryProbeLength) else { return false }
        if start.contains(0) { return true }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return false }
        do {
            _ = try TextFile(decoding: data)
            return false
        } catch {
            return true
        }
    }
}
