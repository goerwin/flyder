import AppKit
import FlyderCore

/// One row: an icon and the name.
@MainActor
final class FileTreeCell: NSTableCellView, NSTextFieldDelegate {
    static let identifier = NSUserInterfaceItemIdentifier("FileTreeCell")
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        // Not assigned to `textField`/`imageView`: AppKit would restyle them (bolder,
        // white) in selected rows, and selection must only change the background.
        label.textColor = .labelColor
        icon.symbolConfiguration = .init(pointSize: Zoom.text(12), weight: .regular)
        label.font = .systemFont(ofSize: Zoom.text(13))
        label.lineBreakMode = .byTruncatingMiddle
        for view in [icon, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Zoom.size(2)),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: Zoom.size(16)),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: Zoom.size(6)),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Zoom.size(-4)),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Gets the typed name (nil: cancelled) and returns whether it was used.
    private var editDone: ((String?) -> Bool)?
    private var nameBeforeEditing = ""

    /// Turns the name into a text field, same font and place, so nothing moves.
    func beginEditing(selectingStem: Bool, done: @escaping (String?) -> Bool) {
        editDone = done
        nameBeforeEditing = label.stringValue
        label.isEditable = true
        label.drawsBackground = true
        label.backgroundColor = .textBackgroundColor
        label.delegate = self
        window?.makeFirstResponder(label)
        // The field editor adds 2pt before the text; without it the name doesn't move.
        (label.currentEditor() as? NSTextView)?.textContainer?.lineFragmentPadding = 0
        let name = label.stringValue as NSString
        let length = selectingStem ? (name.deletingPathExtension as NSString).length : name.length
        label.currentEditor()?.selectedRange = NSRange(location: 0, length: length)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)): finishEditing(nil)
        case #selector(NSResponder.insertNewline(_:)): finishEditing(label.stringValue)
        default: return false
        }
        return true
    }

    /// Clicking away renames, like VS Code.
    func controlTextDidEndEditing(_ notification: Notification) { finishEditing(label.stringValue) }

    private func finishEditing(_ name: String?) {
        guard let done = editDone else { return }
        editDone = nil
        label.isEditable = false
        label.drawsBackground = false
        label.delegate = nil
        let typed = label.stringValue
        label.stringValue = nameBeforeEditing
        if done(name) { label.stringValue = typed }
    }

    /// - Parameter toolTip: the full path, shown on hover (the name may be cut off), like tabs.
    func show(_ node: FileNode, toolTip: String) {
        label.stringValue = node.name
        // On the row and its text, so it shows anywhere on the row.
        self.toolTip = toolTip
        label.toolTip = toolTip
        // Ignored files stay visible, faded, like VS Code (F29).
        label.textColor = node.isIgnored ? Colors.ignored : .labelColor
        // Accessibility help replaces the tooltip's, so it holds both.
        label.setAccessibilityHelp(node.isIgnored ? "\(toolTip) (ignored)" : toolTip)
        // Named for VoiceOver: without a description, it reads the "folder" symbol as "move".
        icon.image = node.isFolder
            ? NSImage(systemSymbolName: "folder", accessibilityDescription: "Folder")
            : NSImage(systemSymbolName: "doc.text", accessibilityDescription: "File")
        icon.contentTintColor = node.isIgnored ? Colors.ignored : node.isFolder ? Colors.folderIcon : Colors.fileIcon
    }
}
