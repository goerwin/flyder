import AppKit
import FlyderCore
import FlyderEditor
import FlyderText

/// One open file (or untitled buffer) and the engine editing it.
@MainActor
final class Document {
    private(set) var url: URL?
    /// The file as last loaded or saved: encoding details, and the saved text.
    private var file: TextFile {
        didSet { savedLength = file.text.utf16.count }
    }
    /// UTF-16 length of the saved text, to tell cheaply when the text can't match it.
    private var savedLength = 0
    /// Hot exit (F2): unsaved text is kept in this backup, rewritten only after new edits.
    private let backupID: UUID
    private var version = 0
    private var backedUpVersion: Int?
    let engine: EditorEngine = SpareEngine.take()
    /// It became dirty or clean, was renamed, or was reloaded.
    var onChange: (() -> Void)?
    /// After each edit, to keep the session up to date (F2). Typing itself redraws nothing else.
    var onEdit: (() -> Void)?

    private(set) var isDirty = false {
        didSet { if isDirty != oldValue { onChange?() } }
    }

    /// - Parameters:
    ///   - unsaved: text restored from the session (hot exit), which starts dirty.
    ///   - backup: the backup `unsaved` was read from.
    ///   - editor: font and layout settings (F32).
    init(url: URL?, file: TextFile, unsaved: TextFile? = nil, backup: UUID? = nil, editor: EditorConfig) {
        self.url = url
        self.file = file
        backupID = backup ?? UUID()
        if unsaved != nil, backup != nil { backedUpVersion = version }
        savedLength = file.text.utf16.count
        engine.apply(editor.settings)
        let text = (unsaved ?? file).text
        // Before the text: turning highlighting on restyles the whole text.
        updateHighlighting(length: text.utf16.count)
        engine.text = text
        isDirty = unsaved != nil
        engine.onTextChange = { [weak self] in
            guard let self else { return }
            version += 1
            // Like VS Code, undoing back to the saved text makes the file clean again. The text
            // is only compared when the lengths match, so typing stays cheap.
            isDirty = !(engine.textLength == savedLength && engine.text == self.file.text)
            onEdit?()
        }
    }

    var title: String { url?.lastPathComponent ?? "Untitled" }

    /// The text as last loaded or saved.
    var savedText: String { file.text }

    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd"]
    static let jsonExtensions: Set<String> = ["json", "jsonc", "json5"]

    /// Highlighting costs ~0.7 s of background work and ~26 MB of memory per MB of text, so
    /// it's off above this many UTF-16 units (F22). Real notes never get near it.
    static let highlightLimit = 5_000_000

    /// What the file's extension says to color it as (F19).
    private var highlighting: Highlighting {
        guard let ext = url?.pathExtension.lowercased() else { return .plain }
        if Self.markdownExtensions.contains(ext) { return .markdown }
        if Self.jsonExtensions.contains(ext) { return .json }
        return .plain
    }

    /// A Markdown or JSON file too big to highlight, as it was opened (it isn't rechecked while typing).
    private(set) var isTooLargeToHighlight = false

    /// Markdown and JSON files are highlighted (F19), other files are plain text.
    private func updateHighlighting(length: Int? = nil) {
        let highlighting = highlighting
        isTooLargeToHighlight = highlighting != .plain && (length ?? engine.textLength) > Self.highlightLimit
        engine.highlighting = isTooLargeToHighlight ? .plain : highlighting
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
        var saved = file
        saved.text = engine.text
        // Through a symlink, the file it points to is saved; an atomic write to the link
        // would replace it with a copy.
        try saved.encoded().write(to: target.resolvingSymlinksInPath(), options: .atomic)
        file = saved
        // Like VS Code, a save is an undo stop: undo can step back to exactly the saved text.
        engine.breakUndoCoalescing()
        self.url = target
        updateHighlighting()
        isDirty = false
    }

    /// The tab's session. Unsaved text that changed since its last backup is added to `backups`.
    func session(backups: inout [UUID: String]) -> TabSession {
        var unsaved: UnsavedText?
        if isDirty {
            if backedUpVersion != version {
                backups[backupID] = engine.text
                backedUpVersion = version
            }
            unsaved = UnsavedText(backup: backupID, lineEnding: file.lineEnding, hasBOM: file.hasBOM)
        }
        return TabSession(unsaved: unsaved, selection: engine.selection, scrollY: engine.scrollY)
    }
}
