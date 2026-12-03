import AppKit
import FlyderCore

/// The tabs of one window and what each one holds (F7): a document, a file that isn't
/// text, or a tab restored from the session that's read only when needed (F3, speed).
/// It keeps their unsaved text (F2) and follows their files on disk (F23).
@MainActor
final class OpenTabs {
    /// A tab ready to be shown.
    enum Shown {
        /// `restored`: the selection and scroll to put back, the first time it's shown.
        case document(Document, restored: TabSession?)
        case unsupported(UnsupportedFileView)
        /// Its file is being read in the background; `onLoad` says when it's done.
        case loading
    }

    private enum Content {
        /// Not read yet.
        case notLoaded
        /// Read in the background (a file kept only in iCloud downloads first). The token tells
        /// this read from a later one.
        case loading(token: UUID)
        case document(Document)
        /// Not text (an image, a PDF...): the tab says so.
        case unsupported(UnsupportedFileView)
    }

    private struct State {
        var content = Content.notLoaded
        /// From the session, until the tab is first shown: its unsaved text (until read) and
        /// the selection and scroll to put back.
        var restored: TabSession?
        /// The file on disk when last read, saved or checked (F23).
        var stamp: FileStamp?
        /// Unsaved changes, and the file also changed on disk: "Reload / Keep Mine".
        var hasConflict = false
        /// The file changed on disk while the document had unsaved changes, so the document's
        /// saved text is no longer what's on disk, even after "Keep Mine".
        var isSavedTextOutdated = false
        /// Gone from disk with its unsaved changes kept: saving recreates it.
        var isDeleted = false
    }

    /// Any change that closes tabs also drops what they held, so nothing outlives its tab.
    var list: TabList {
        didSet { states = states.filter { id, _ in list.tabs.contains { $0.id == id } } }
    }
    private var states: [UUID: State]
    /// Files shown in this window, most recent first, for Cmd+P.
    private(set) var recentPaths: [String]
    /// Font and layout of every document (F32).
    var editor: EditorConfig {
        didSet { if editor != oldValue { documents.forEach { $0.engine.apply(editor.settings) } } }
    }
    /// A document became dirty or clean, was renamed or reloaded.
    var onChange: (() -> Void)?
    /// A document was edited.
    var onEdit: (() -> Void)?
    /// The cursor moved in the tab with this ID.
    var onSelectionChange: ((UUID) -> Void)?
    /// A tab read in the background is ready to show, or, with an error, couldn't be read and was closed.
    var onLoad: ((UUID, Error?) -> Void)?

    private let fileSystem: FileSystem
    /// Reads the backups of unsaved text (F2).
    private let store: SessionStore
    private let unsavedFiles: UnsavedFiles
    private let history: HistoryWriter

    init(
        session: WindowSession, editor: EditorConfig, fileSystem: FileSystem, store: SessionStore, unsavedFiles: UnsavedFiles,
        history: HistoryWriter
    ) {
        list = session.tabs
        states = session.tabStates.mapValues { State(restored: $0) }
        recentPaths = session.recentPaths
        self.editor = editor
        self.fileSystem = fileSystem
        self.store = store
        self.unsavedFiles = unsavedFiles
        self.history = history
    }

    // MARK: Reading

    /// The documents read so far.
    var documents: [Document] {
        list.tabs.compactMap { document($0.id) }
    }

    /// The tab's document, if it has been read.
    func document(_ id: UUID) -> Document? {
        if case .document(let document) = states[id]?.content { return document }
        return nil
    }

    func unsupportedView(_ id: UUID) -> UnsupportedFileView? {
        if case .unsupported(let view) = states[id]?.content { return view }
        return nil
    }

    func title(of tab: Tab) -> String {
        document(tab.id)?.title ?? tab.path.map { ($0 as NSString).lastPathComponent } ?? "Untitled"
    }

    func isDeleted(_ tab: Tab) -> Bool { states[tab.id]?.isDeleted == true }
    func hasConflict(_ id: UUID) -> Bool { states[id]?.hasConflict == true }

    var isDirty: Bool { list.tabs.contains(where: hasUnsaved) }

    /// Unsaved untitled text exists nowhere else, so its window is kept when Flyder opens other paths.
    var hasUnsavedUntitledText: Bool { list.tabs.contains { $0.path == nil && hasUnsaved($0) } }

    /// Also true for a restored tab that hasn't been read yet.
    func hasUnsaved(_ tab: Tab) -> Bool {
        if let document = document(tab.id) { return document.isDirty }
        return states[tab.id]?.restored?.unsaved != nil || tab.path.map { unsavedFiles.byPath[$0] != nil } == true
    }

    /// The tab showing `path`, also when it's opened through a symlink or with different
    /// letter case (F9).
    func tab(showing path: String) -> Tab? {
        if let tab = list.tab(withPath: path) { return tab }
        guard let stamp = fileSystem.stamp(of: path) else { return nil }
        return list.tabs.first { states[$0.id]?.stamp?.isSameFile(as: stamp) == true }
    }

    // MARK: Opening

    /// Opens `path` as a tab, or makes its tab active. Throws if the file can't be read. A file
    /// kept only in iCloud is read in the background instead: its tab shows right away, and
    /// `onLoad` reports how reading it went.
    @discardableResult
    func open(path: String, preview: Bool = false) throws -> Tab {
        if let existing = tab(showing: path), let existingPath = existing.path {
            return list.open(path: existingPath, preview: preview)
        }
        // Stamped before reading, so a change made meanwhile is caught by the next check.
        let stamp = fileSystem.stamp(of: path)
        let kept = unsavedFiles.byPath[path]
        let content = fileSystem.needsDownload(path) ? nil : try load(path, kept: kept)
        let blank = blankUntitledTab
        let tab = list.open(path: path, preview: preview)
        states[tab.id] = State(stamp: stamp)
        if let content { setContent(content, for: tab.id) } else { startLoading(tab.id, path: path, kept: kept) }
        // Like VS Code: an empty Untitled tab that was never typed in gives its place to the file.
        if let blank { close(blank) }
        return tab
    }

    /// The active tab, if it's Untitled, empty and never edited.
    private var blankUntitledTab: UUID? {
        guard let tab = list.active, tab.path == nil, let document = document(tab.id),
              !document.isDirty, document.engine.textLength == 0 else { return nil }
        return tab.id
    }

    @discardableResult
    func openUntitled() -> Tab {
        let tab = list.openUntitled()
        states[tab.id] = State()
        setContent(.document(Document(url: nil, file: TextFile(), editor: editor)), for: tab.id)
        return tab
    }

    /// The tab, read if needed, to be shown now. Nil when its file is gone and nothing was
    /// unsaved: the tab is closed.
    func show(_ id: UUID) -> Shown? {
        guard let tab = list.tabs.first(where: { $0.id == id }) else { return nil }
        switch states[id]?.content ?? .notLoaded {
        case .loading:
            return .loading
        case .notLoaded:
            if let path = tab.path, fileSystem.needsDownload(path) {
                startLoading(id, path: path, kept: kept(tab))
                return .loading
            }
        case .document, .unsupported:
            break
        }
        guard let document = document(loading: tab) else {
            if let view = unsupportedView(id) {
                states[id]?.restored = nil
                return .unsupported(view)
            }
            close(id)  // also forgets unsaved text whose backup is gone
            return nil
        }
        if let path = tab.path {
            recentPaths.removeAll { $0 == path }
            recentPaths.insert(path, at: 0)
            if recentPaths.count > 30 { recentPaths.removeLast() }
        }
        let restored = states[id]?.restored
        states[id]?.restored = nil
        return .document(document, restored: restored)
    }

    /// The tab's document, read now if it was restored and not shown yet (to save it or ask
    /// about closing it). Showing it is separate: what's on screen doesn't change. Nil for a
    /// file Flyder can't edit, or one that's gone with nothing unsaved. A tab still reading in
    /// the background is read now, waiting for it.
    func document(loading tab: Tab) -> Document? {
        if let document = document(tab.id) { return document }
        if unsupportedView(tab.id) != nil { return nil }
        // Read now instead, and the background read is dropped. `onLoad` still fires, so the
        // tab stops showing "Loading...".
        var wasLoading = false
        if case .loading = states[tab.id]?.content { wasLoading = true }
        defer { if wasLoading { onLoad?(tab.id, nil) } }
        let kept = kept(tab)
        let content: Content
        if let path = tab.path {
            states[tab.id, default: State()].stamp = fileSystem.stamp(of: path)
            guard let loaded = try? load(path, kept: kept) else { return nil }
            content = loaded
        } else {
            content = .document(Document(url: nil, file: TextFile(), unsaved: kept.flatMap(unsavedText), backup: kept?.backup, editor: editor))
        }
        setContent(content, for: tab.id)
        return document(tab.id)
    }

    /// The unsaved text kept for the tab: from its session, or by its path. It's read from its backup only when the tab is.
    private func kept(_ tab: Tab) -> UnsavedText? {
        states[tab.id]?.restored?.unsaved ?? tab.path.flatMap { unsavedFiles.byPath[$0] }
    }

    private func load(_ path: String, kept: UnsavedText?) throws -> Content {
        try content(of: path, read: Result { try fileSystem.read(path) }, kept: kept)
    }

    /// Reads the file off the main thread, then shows it in the tab if the tab is still waiting for this read.
    private func startLoading(_ id: UUID, path: String, kept: UnsavedText?) {
        let token = UUID()
        states[id, default: State()].content = .loading(token: token)
        let fileSystem = fileSystem
        Task { [weak self] in
            let read = await Task.detached(priority: .userInitiated) { Result { try fileSystem.read(path) } }.value
            self?.finishLoading(id, token: token, read: read, kept: kept)
        }
    }

    private func finishLoading(_ id: UUID, token: UUID, read: Result<Data, Error>, kept: UnsavedText?) {
        // Closed, replaced by another preview, or read some other way meanwhile.
        guard case .loading(let current) = states[id]?.content, current == token,
              let path = list.tabs.first(where: { $0.id == id })?.path else { return }
        do {
            // At its current path: the file may have moved while it was read.
            setContent(try content(of: path, read: read, kept: kept), for: id)
            onLoad?(id, nil)
        } catch {
            close(id)
            onLoad?(id, error)
        }
    }

    /// What a tab shows for the file at `path`, from its bytes (`read`), with its `kept` unsaved
    /// text: a document, or a file Flyder can't edit as text. Kept unsaved text always shows, also
    /// when the file is gone (saving recreates it) or no longer text. Throws when there's nothing to show.
    private func content(of path: String, read: Result<Data, Error>, kept: UnsavedText?) throws -> Content {
        let url = URL(fileURLWithPath: path)
        let unsaved = kept.flatMap(unsavedText)
        do {
            let file = try TextFile(decoding: read.get())
            return .document(Document(url: url, file: file, unsaved: unsaved, backup: kept?.backup, editor: editor))
        } catch {
            if let unsaved { return .document(Document(url: url, file: unsaved, unsaved: unsaved, backup: kept?.backup, editor: editor)) }
            if error is TextFileError { return .unsupported(UnsupportedFileView(path: path)) }
            throw error
        }
    }

    private func unsavedText(_ unsaved: UnsavedText) -> TextFile? {
        store.readBackup(unsaved.backup).map(unsaved.file)
    }

    private func setContent(_ content: Content, for id: UUID) {
        states[id, default: State()].content = content
        if case .document(let document) = content { observe(document, id: id) }
    }

    private func observe(_ document: Document, id: UUID) {
        document.onChange = { [weak self] in self?.onChange?() }
        document.onEdit = { [weak self, weak document] in
            guard let self, let document else { return }
            // Editing a preview tab keeps it, like VS Code, even one that opened with unsaved text.
            if document.isDirty, list.tabs.first(where: { $0.id == id })?.isPreview == true {
                list.promote(id)
                onChange?()
            }
            onEdit?()
        }
        document.engine.onSelectionChange = { [weak self] in self?.onSelectionChange?(id) }
    }

    // MARK: Closing and saving

    /// Closed after "Don't Save" or a save: opening the file again shows it as on disk.
    func close(_ id: UUID) {
        if let path = list.tabs.first(where: { $0.id == id })?.path { unsavedFiles.byPath[path] = nil }
        list.close(id)
    }

    /// The window closes after its unsaved text was saved or discarded.
    func forgetUnsavedFiles() {
        for path in list.tabs.compactMap(\.path) { unsavedFiles.byPath[path] = nil }
    }

    /// Writes the tab's document to its file, which must have one.
    func save(_ id: UUID) throws {
        guard let document = document(id), let path = document.url?.path else { return }
        let previous = textOnDisk(path, known: states[id]?.isSavedTextOutdated == true ? nil : document.savedText)
        try document.save()
        keepVersions(of: path, previous: previous, saved: document.savedText)
        states[id]?.stamp = fileSystem.stamp(of: path)
        states[id]?.isSavedTextOutdated = false
        states[id]?.isDeleted = false
        states[id]?.hasConflict = false
        list.promote(id)
    }

    /// Save As: the tab now shows `url`.
    func save(_ id: UUID, to url: URL) throws {
        guard let document = document(id) else { return }
        let previous = textOnDisk(url.path)
        try document.save(to: url)
        keepVersions(of: url.path, previous: previous, saved: document.savedText)
        states[id]?.isSavedTextOutdated = false
        if let old = list.tabs.first(where: { $0.id == id })?.path { unsavedFiles.byPath[old] = nil }
        list.setPath(url.path, for: id)
        states[id]?.stamp = fileSystem.stamp(of: url.path)
        states[id]?.isDeleted = false
        states[id]?.hasConflict = false
    }

    /// "Reload" or "Keep Mine" on the changed-on-disk bar. The bar goes away even if
    /// reloading fails.
    func resolveConflict(_ id: UUID, reload: Bool) throws {
        defer { states[id]?.hasConflict = false }
        if reload {
            keepDiscardedText(id)
            try document(id)?.reload()
        }
    }

    /// Unsaved text about to be thrown away ("Reload", "Don't Save") is kept in the file's history.
    func keepDiscardedText(_ id: UUID) {
        guard let document = document(id), let path = document.url?.path else { return }
        history.record(document.engine.text, of: path, reason: .discarded)
    }

    /// The file's text before a save writes over it: `known` (the text last read or saved) when
    /// it's still what's on disk, otherwise read now. Nil for a new file, or one kept only in
    /// iCloud (reading it would download it first).
    private func textOnDisk(_ path: String, known: String? = nil) -> String? {
        guard fileSystem.stamp(of: path) != nil else { return nil }
        if let known { return known }
        guard !fileSystem.needsDownload(path), let data = try? fileSystem.read(path) else { return nil }
        return try? TextFile(decoding: data).text
    }

    /// The file as it was before the save (if Flyder hadn't kept it already), then the saved text.
    private func keepVersions(of path: String, previous: String?, saved: String) {
        if let previous, !previous.isEmpty { history.record(previous, of: path, reason: .original) }
        history.record(saved, of: path, reason: .saved)
    }

    /// The window's tabs for the session. Unsaved text that changed since its last backup is
    /// added to `backups`; files' unsaved text goes to `unsavedFiles` (kept by path).
    func session(backups: inout [UUID: String]) -> [UUID: TabSession] {
        var sessions: [UUID: TabSession] = [:]
        for tab in list.tabs {
            guard let state = states[tab.id] else { continue }
            switch state.content {
            case .document(let document):
                var session = document.session(backups: &backups)
                // Read to be saved but never shown: it keeps the restored place.
                if let restored = state.restored {
                    session.selection = restored.selection
                    session.scrollY = restored.scrollY
                }
                if let path = document.url?.path {
                    unsavedFiles.byPath[path] = session.unsaved
                    session.unsaved = nil
                }
                sessions[tab.id] = session
            case .notLoaded, .loading:
                sessions[tab.id] = state.restored
            case .unsupported:
                break
            }
        }
        return sessions
    }

    // MARK: Changes on disk (F23)

    /// Tabs follow a renamed or moved file, or files inside a renamed folder.
    func pathDidMove(from source: String, to destination: String) {
        for tab in list.tabs {
            guard let path = tab.path, let moved = PathMove.moved(path, from: source, to: destination) else { continue }
            list.setPath(moved, for: tab.id)
            document(tab.id)?.fileDidMove(to: URL(fileURLWithPath: moved))
        }
        recentPaths = recentPaths.map { PathMove.moved($0, from: source, to: destination) ?? $0 }
    }

    /// Tabs of trashed files close, unless they have unsaved changes: those stay, marked
    /// deleted, and saving recreates the file (F26).
    func pathWasTrashed(_ trashed: String) {
        for tab in list.tabs {
            guard let path = tab.path, PathMove.isAffected(path, by: trashed) else { continue }
            if hasUnsaved(tab) {
                states[tab.id, default: State()].isDeleted = true
            } else {
                list.close(tab.id)
            }
        }
    }

    /// Catches up with each tab's file: edited, renamed, moved or deleted outside Flyder.
    /// Returns the files found moved, which these tabs already follow; whatever else refers
    /// to them (their unsaved text, other windows) is up to the caller.
    @discardableResult
    func checkFiles() -> [(from: String, to: String)] {
        var moves: [(from: String, to: String)] = []
        for tab in list.tabs {
            guard let path = tab.path else { continue }
            guard let known = states[tab.id]?.stamp else {
                // Restored tabs are stamped on the first check, after launch.
                states[tab.id, default: State()].stamp = fileSystem.stamp(of: path)
                continue
            }
            switch DiskCheck.change(of: path, known: known, in: fileSystem) {
            case .unchanged:
                break
            case .moved(let destination):
                pathDidMove(from: path, to: destination)
                states[tab.id]?.isDeleted = false
                moves.append((path, destination))
            case .deleted:
                states[tab.id]?.isDeleted = true
            case .modified(let stamp):
                states[tab.id]?.stamp = stamp
                states[tab.id]?.isDeleted = false
                // Tabs not read yet read the file when shown.
                guard let document = document(tab.id) else { continue }
                if document.isDirty {
                    states[tab.id]?.hasConflict = true
                    states[tab.id]?.isSavedTextOutdated = true
                } else {
                    try? document.reload()
                }
            }
        }
        return moves
    }
}
