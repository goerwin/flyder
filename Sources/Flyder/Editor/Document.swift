import AppKit
import FlyderCore

/// One open file (or untitled buffer) and the engine editing it.
@MainActor
final class Document {
    private(set) var url: URL?
    /// Encoding details of the file on disk; `text` is only up to date after load/save.
    private var file: TextFile
    let engine: EditorEngine = TextViewEngine()
    var onChange: (() -> Void)?

    private(set) var isDirty = false {
        didSet { if isDirty != oldValue { onChange?() } }
    }

    /// - Parameter unsaved: text restored from the session (hot exit), which starts dirty.
    init(url: URL?, file: TextFile, unsaved: TextFile? = nil) {
        self.url = url
        self.file = file
        engine.text = (unsaved ?? file).text
        isDirty = unsaved != nil
        engine.onTextChange = { [weak self] in
            self?.isDirty = true
            self?.onChange?()
        }
    }

    convenience init(contentsOf url: URL, unsaved: TextFile? = nil) throws {
        try self.init(url: url, file: TextFile(decoding: Data(contentsOf: url)), unsaved: unsaved)
    }

    var title: String { url?.lastPathComponent ?? "Untitled" }

    /// The file was renamed or moved on disk.
    func fileDidMove(to url: URL) {
        self.url = url
        onChange?()
    }

    func save(to url: URL? = nil) throws {
        guard let target = url ?? self.url else { return }
        file.text = engine.text
        try file.encoded().write(to: target, options: .atomic)
        self.url = target
        isDirty = false
    }

    var session: TabSession {
        var unsaved: TextFile?
        if isDirty {
            unsaved = file
            unsaved?.text = engine.text
        }
        return TabSession(unsaved: unsaved, selection: engine.selection, scrollY: engine.scrollY)
    }
}
