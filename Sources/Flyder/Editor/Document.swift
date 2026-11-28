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

    /// - Parameters:
    ///   - unsaved: text restored from the session (hot exit), which starts dirty.
    ///   - editor: font and layout settings (F32).
    init(url: URL?, file: TextFile, unsaved: TextFile? = nil, editor: EditorConfig) {
        self.url = url
        self.file = file
        engine.apply(editor)
        engine.text = (unsaved ?? file).text
        isDirty = unsaved != nil
        updateHighlighting()
        engine.onTextChange = { [weak self] in
            self?.isDirty = true
            self?.onChange?()
        }
    }

    convenience init(contentsOf url: URL, unsaved: TextFile? = nil, editor: EditorConfig) throws {
        try self.init(url: url, file: TextFile(decoding: Data(contentsOf: url)), unsaved: unsaved, editor: editor)
    }

    var title: String { url?.lastPathComponent ?? "Untitled" }

    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd"]

    /// Markdown files are highlighted (F19), other files are plain text.
    private func updateHighlighting() {
        engine.highlightsMarkdown = url.map { Self.markdownExtensions.contains($0.pathExtension.lowercased()) } ?? false
    }

    /// The file was renamed or moved on disk.
    func fileDidMove(to url: URL) {
        self.url = url
        updateHighlighting()
        onChange?()
    }

    /// Replaces the text with the file's current contents (it changed on disk, F23),
    /// keeping the cursor and scroll position.
    func reload() throws {
        guard let url else { return }
        let file = try TextFile(decoding: Data(contentsOf: url))
        self.file = file
        if file.text != engine.text {
            let (selection, scrollY) = (engine.selection, engine.scrollY)
            engine.text = file.text
            engine.selection = selection
            engine.scrollY = scrollY
        }
        isDirty = false
        onChange?()
    }

    func save(to url: URL? = nil) throws {
        guard let target = url ?? self.url else { return }
        file.text = engine.text
        try file.encoded().write(to: target, options: .atomic)
        self.url = target
        updateHighlighting()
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
