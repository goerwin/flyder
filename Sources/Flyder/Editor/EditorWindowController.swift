import AppKit
import FlyderCore

/// One window editing one file (tabs arrive in M2).
@MainActor
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    private(set) var fileURL: URL?
    private var file: TextFile
    private let engine: EditorEngine = TextViewEngine()
    private let contentView: EditorWindowView
    var onClose: ((EditorWindowController) -> Void)?

    private(set) var isDirty = false {
        didSet {
            window?.isDocumentEdited = isDirty
            contentView.isDirty = isDirty
        }
    }

    init(fileURL: URL?, file: TextFile) {
        self.fileURL = fileURL
        self.file = file
        contentView = EditorWindowView(editor: engine.view)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isRestorable = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .clear
        window.minSize = NSSize(width: 360, height: 240)
        window.contentView = contentView
        super.init(window: window)
        window.delegate = self
        engine.text = file.text
        engine.onTextChange = { [weak self] in self?.isDirty = true }
        updateTitle()
    }

    convenience init(contentsOf url: URL) throws {
        try self.init(fileURL: url, file: TextFile(decoding: Data(contentsOf: url)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(cascadingFrom previous: NSWindow?) {
        guard let window else { return }
        if let previous {
            window.setFrameTopLeftPoint(previous.cascadeTopLeft(from: NSPoint(x: previous.frame.minX, y: previous.frame.maxY)))
        } else {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        engine.focus()
        window.displayIfNeeded()
        LaunchBenchmark.markWindowReady()
    }

    // MARK: Saving

    @objc func saveDocument(_ sender: Any?) {
        save(completion: nil)
    }

    @objc func saveDocumentAs(_ sender: Any?) {
        chooseSaveLocation(completion: nil)
    }

    private func save(completion: ((Bool) -> Void)?) {
        guard let fileURL else {
            chooseSaveLocation(completion: completion)
            return
        }
        file.text = engine.text
        do {
            try file.encoded().write(to: fileURL, options: .atomic)
            isDirty = false
            completion?(true)
        } catch {
            presentError(error)
            completion?(false)
        }
    }

    private func chooseSaveLocation(completion: ((Bool) -> Void)?) {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileURL?.lastPathComponent ?? "Untitled.md"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else {
                completion?(false)
                return
            }
            fileURL = url
            updateTitle()
            save(completion: completion)
        }
    }

    private func updateTitle() {
        let title = fileURL?.lastPathComponent ?? "Untitled"
        window?.title = title
        contentView.title = title
        window?.representedURL = fileURL
    }

    // MARK: Closing

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to \"\(sender.title)\"?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save").hasDestructiveAction = true
        alert.beginSheetModal(for: sender) { [weak self] response in
            switch response {
            case .alertFirstButtonReturn:
                self?.save { saved in if saved { sender.close() } }
            case .alertThirdButtonReturn:
                sender.close()
            default:
                break
            }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        onClose?(self)
    }
}
