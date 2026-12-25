import FlyderCore
import Foundation
import Observation

/// The open folder: choosing it, getting it back on launch with the file you were on, its
/// files, Recent, and the open file.
@MainActor
@Observable
final class FolderModel {
    enum Screen: Equatable {
        /// Getting the saved folder back.
        case launching
        /// No folder yet, or the saved one is gone (`message` says so).
        case onboarding(message: String?)
        case folder(name: String)
    }

    struct OpenFile: Equatable {
        enum Content: Equatable {
            static func == (a: Content, b: Content) -> Bool {
                switch (a, b) {
                case (.loading, .loading), (.downloading, .downloading), (.unsupported, .unsupported): true
                case let (.document(a), .document(b)): a === b
                case let (.failed(a), .failed(b)): a == b
                default: false
                }
            }

            case loading
            /// Only in iCloud, being downloaded.
            case downloading
            case document(DocumentSession)
            /// Binary, or not UTF-8.
            case unsupported
            case failed(String)
        }

        let path: String
        var content: Content
        /// Where the editor starts: the caret and scroll saved for this file, if any.
        var caret = 0
        var scroll = 0.0
        /// A new note: the editor takes the keyboard.
        var startsTyping = false

        var document: DocumentSession? {
            if case .document(let document) = content { document } else { nil }
        }
    }

    private(set) var screen = Screen.launching
    /// The open file changed elsewhere while it had unsaved edits: its new contents, until
    /// `keepMine()` or `useTheirs()`.
    private(set) var conflict: TextFile?
    private(set) var tree: [FileNode] = []
    private(set) var file: OpenFile?
    /// The folder's files, for the filter.
    private(set) var files: [String] = []
    var expanded: Set<String> { state.expanded }

    /// The last opened files, but the open one, that still exist.
    var recent: [String] {
        let existing = Set(files)
        return Array(state.recent.paths.filter { $0 != file?.path && existing.contains($0) }.prefix(3))
    }

    private var state: SavedState
    private let bookmarks: Bookmarks
    private let memory: StateMemory
    private let connect: (URL) -> FolderAccess
    private let history: HistoryWriter
    private let autosavePause: () async throws -> Void
    private let finder = FileFinder()
    private(set) var folder: URL?
    private var access: FolderAccess?
    private var watch: FileWatching?

    /// - Parameter autosavePause: how long an edited file waits after the last edit to save.
    init(
        bookmarks: Bookmarks, memory: StateMemory, connect: @escaping (URL) -> FolderAccess, history: HistoryWriter,
        autosavePause: @escaping () async throws -> Void = { try await Task.sleep(for: .seconds(1)) }
    ) {
        self.bookmarks = bookmarks
        self.memory = memory
        self.connect = connect
        self.history = history
        self.autosavePause = autosavePause
        state = memory.load()
    }

    // MARK: Folder

    /// Opens the folder and file from the last launch, or shows onboarding.
    func launch() async {
        findVoiceNote()
        guard let saved = state.folderBookmark else {
            screen = .onboarding(message: nil)
            return
        }
        guard let (folder, isStale) = try? bookmarks.resolve(saved) else {
            screen = .onboarding(message: "The folder Flyder had open can't be found. Open it again.")
            return
        }
        bookmarks.startAccess(to: folder)
        if isStale, let fresh = try? bookmarks.bookmark(for: folder) { state.folderBookmark = fresh }
        await open(folder, restoring: true)
    }

    /// A folder picked by the user.
    func choose(_ folder: URL) async {
        bookmarks.startAccess(to: folder)
        let bookmark: Data
        do {
            bookmark = try bookmarks.bookmark(for: folder)
        } catch {
            bookmarks.stopAccess(to: folder)
            screen = .onboarding(message: "Flyder can't open “\(folder.lastPathComponent)”. Try another folder.")
            return
        }
        await flush()
        // Another folder: nothing of the old one applies. The default note can be anywhere.
        state = SavedState(folderBookmark: bookmark, voiceNoteBookmark: state.voiceNoteBookmark)
        await open(folder, restoring: false)
    }

    /// Lists `newFolder` and, when `restoring`, reads the saved file at the same time, so its
    /// text shows as early as possible.
    private func open(_ newFolder: URL, restoring: Bool) async {
        let newAccess = connect(newFolder)
        let saved = restoring ? state.file : nil
        async let listed = newAccess.list()
        async let restored = Self.read(saved, from: newAccess)
        let listing: FolderListing
        do {
            listing = try await listed
        } catch {
            _ = await restored
            // The bookmark stays: the folder may come back (an iCloud folder still syncing).
            bookmarks.stopAccess(to: newFolder)
            screen = .onboarding(message: "“\(newFolder.lastPathComponent)” can't be found. Open it again.")
            return
        }
        if let folder, folder != newFolder { bookmarks.stopAccess(to: folder) }
        folder = newFolder
        access = newAccess
        show(listing)
        screen = .folder(name: newFolder.lastPathComponent)
        if let saved, listing.files.contains(saved) {
            show(saved, content: await restored, caret: state.caret, scroll: state.scroll, reveal: false)
        } else {
            watch?.stop()
            file = nil
            _ = await restored
            if let last = recent.first { await openFile(last) } else { save() }
        }
    }

    private nonisolated static func read(_ path: String?, from access: FolderAccess) async -> Result<TextFile, Error>? {
        guard let path else { return nil }
        do { return .success(try await access.read(path)) } catch { return .failure(error) }
    }

    private func show(_ listing: FolderListing) {
        files = listing.files.sorted()
        tree = FileTree.build(files: listing.files, folders: listing.folders)
    }

    func refresh() async {
        findVoiceNote()
        guard let access, let listing = try? await access.list() else { return }
        show(listing)
    }

    // MARK: Files

    func openFile(_ path: String) async {
        guard let access, path != file?.path else { return }
        await flush()
        file = OpenFile(path: path, content: access.needsDownload(path) ? .downloading : .loading)
        let result = await Self.read(path, from: access)
        // Another file may have been opened meanwhile.
        guard file?.path == path else { return }
        show(path, content: result, caret: 0, scroll: 0)
    }

    /// - Parameter reveal: opens the file's folders in the tree (not when restoring: folders
    ///   closed by hand stay closed).
    private func show(_ path: String, content result: Result<TextFile, Error>?, caret: Int, scroll: Double, startsTyping: Bool = false, reveal: Bool = true) {
        let content: OpenFile.Content = switch result {
        case .success(let read): .document(session(path, read))
        case .failure(is TextFileError): .unsupported
        case .failure(let error): .failed(error.localizedDescription)
        case nil: .failed("The file couldn't be read.")
        }
        file = OpenFile(path: path, content: content, caret: caret, scroll: scroll, startsTyping: startsTyping)
        conflict = nil
        watch?.stop()
        watch = access?.watch(path) { event in
            Task { @MainActor [weak self] in await self?.handle(event, of: path) }
        }
        state.file = path
        state.caret = caret
        state.scroll = scroll
        state.recent.add(path)
        if reveal { state.expanded.formUnion(FileTree.ancestors(of: path)) }
        save()
    }

    /// Every save keeps versions (F36): the file as it was before Flyder first wrote over it
    /// (later saves find it already kept), then the saved text.
    private func session(_ path: String, _ file: TextFile) -> DocumentSession {
        let (access, history, key) = (access, history, historyKey(path))
        return DocumentSession(path: path, file: file, save: { file, previous in
            guard let access else { return }
            try await Self.write(file, over: previous, to: path, access, history, key)
        }, pause: autosavePause)
    }

    private static func write(
        _ file: TextFile, over previous: String, to path: String, _ access: FolderAccess, _ history: HistoryWriter, _ key: String
    ) async throws {
        try await access.write(file, to: path)
        if !previous.isEmpty { history.record(previous, of: key, reason: .original) }
        history.record(file.text, of: key, reason: .saved)
    }

    /// History is kept by the file's full path, like on the Mac.
    private func historyKey(_ path: String) -> String {
        (folder?.path ?? "") + "/" + path
    }

    /// A new empty note next to the open file (or at the top), named "Untitled.md", "Untitled 2.md"...
    func newNote() async {
        guard let access else { return }
        let folder = file.map { ($0.path as NSString).deletingLastPathComponent } ?? ""
        let taken = Set(files)
        let name = FileNaming.freeName("Untitled.md") { taken.contains(Self.join(folder, $0)) }
        let path = Self.join(folder, name)
        do {
            try await access.create(path)
        } catch {
            return
        }
        await flush()
        await refresh()
        show(path, content: .success(TextFile()), caret: 0, scroll: 0, startsTyping: true)
    }

    /// Renames the open file in its folder.
    func rename(to name: String) async throws {
        guard let access, let current = file else { return }
        let newName = try FileNaming.validate(name)
        let newPath = Self.join((current.path as NSString).deletingLastPathComponent, newName)
        guard newPath != current.path else { return }
        await flush()
        try await access.move(current.path, to: newPath)
        followMove(of: current.path, to: newPath)
        await refresh()
        let result = await Self.read(newPath, from: access)
        show(newPath, content: result, caret: state.caret, scroll: state.scroll)
    }

    /// What's kept about a file goes with it to its new path.
    private func followMove(of path: String, to newPath: String) {
        history.moved(historyKey(path), to: historyKey(newPath))
        state.recent = RecentItems(paths: state.recent.paths.map { $0 == path ? newPath : $0 })
        if let folder, voiceNote?.path(in: folder) == path { try? keepVoiceNote(folder.appending(path: newPath)) }
    }

    func url(of path: String) -> URL? { access?.url(of: path) }

    /// The path in the open folder. Nil when the file is somewhere else.
    func path(of file: URL) -> String? { folder.flatMap(file.path(in:)) }

    // MARK: The default note

    /// Where voice notes go: any text file, in the open folder or not. Nil when there's none
    /// yet, or it's gone.
    private(set) var voiceNote: URL?

    /// - Parameter note: picked by the user. Throws when it can't be read as text.
    func setVoiceNote(_ note: URL) async throws {
        bookmarks.startAccess(to: note)
        defer { bookmarks.stopAccess(to: note) }
        _ = try await connect(note.deletingLastPathComponent()).read(note.lastPathComponent)
        try keepVoiceNote(note)
        await refresh()
    }

    private func keepVoiceNote(_ note: URL) throws {
        let bookmark = try bookmarks.bookmark(for: note)
        state.voiceNoteBookmark = bookmark
        save()
        // A resolved bookmark has its own access, also after the folder it's in is closed.
        useVoiceNote((try? bookmarks.resolve(bookmark))?.url ?? note)
    }

    /// Also after each save: it puts a new file in place of the old one, and the bookmark must
    /// be made again to keep finding it.
    private func findVoiceNote() {
        guard let saved = state.voiceNoteBookmark else { return }
        guard let (note, isStale) = try? bookmarks.resolve(saved) else {
            // Only works if there's still a file.
            if let voiceNote, (try? keepVoiceNote(voiceNote)) != nil { return }
            return useVoiceNote(nil)
        }
        // Deleted in Files: bookmarks follow it there.
        guard !note.pathComponents.contains(".Trash") else { return useVoiceNote(nil) }
        useVoiceNote(note)
        if isStale { try? keepVoiceNote(note) }
    }

    private func useVoiceNote(_ note: URL?) {
        guard note != voiceNote else { return }
        if let note { bookmarks.startAccess(to: note) }
        if let voiceNote { bookmarks.stopAccess(to: voiceNote) }
        voiceNote = note
    }

    /// Changes the text of a note in the open folder, or of the default note, keeping its
    /// versions like any save. When `change` returns nil the file stays as it is, and the
    /// result is false.
    func edit(_ note: URL, _ change: (String) -> String?) async throws -> Bool {
        defer { findVoiceNote() }
        if let access, let path = path(of: note) { return try await edit(path, in: access, historyKey(path), change) }
        guard note == voiceNote else { throw CocoaError(.fileNoSuchFile) }
        return try await edit(note.lastPathComponent, in: connect(note.deletingLastPathComponent()), note.path, change)
    }

    private func edit(_ path: String, in access: FolderAccess, _ key: String, _ change: (String) -> String?) async throws -> Bool {
        let isOpen = { key == self.file.map { self.historyKey($0.path) } }
        if isOpen(), let document = file?.document {
            await checkOpenFile()
            // Which text to keep isn't decided yet.
            guard conflict == nil else { throw CocoaError(.fileWriteUnknown) }
            let before = document.text
            guard let after = change(before) else { return false }
            await document.replace(with: after)
            if case .failed = document.status {
                if document.text == after { await document.replace(with: before) }
                throw CocoaError(.fileWriteUnknown)
            }
            return true
        }
        let current = try await access.read(path)
        guard let text = change(current.text) else { return false }
        var next = current
        next.text = text
        try await Self.write(next, over: current.text, to: path, access, history, key)
        // Opened meanwhile, maybe with the old text.
        if isOpen() { await checkOpenFile() }
        return true
    }

    // MARK: Changes from elsewhere

    private func handle(_ event: FileEvent, of path: String) async {
        guard file?.path == path else { return }
        switch event {
        case .changed:
            await checkOpenFile()
        case .moved(let newPath?):
            guard newPath != path, let access else { return }
            followMove(of: path, to: newPath)
            let text = file?.document?.text
            await refresh()
            let result = await Self.read(newPath, from: access)
            show(newPath, content: result, caret: state.caret, scroll: state.scroll)
            // Unsaved edits come along.
            if let text { file?.document?.edit(text) }
        case .moved(nil), .deleted:
            await closeGoneFile()
        }
    }

    /// The open file was deleted, or moved out of the folder, elsewhere. Its text goes to
    /// Recently Deleted, and the most recent other file opens.
    private func closeGoneFile() async {
        guard let current = file else { return }
        current.document?.stop()
        if let text = current.document?.text { history.record(text, of: historyKey(current.path), reason: .deleted) }
        watch?.stop()
        file = nil
        state.file = nil
        await refresh()
        if let next = recent.first { await openFile(next) } else { save() }
    }

    /// Looks for changes made elsewhere (also when the app comes back to the foreground). With
    /// no unsaved edits, the new text just shows; with some, `conflict` asks which to keep.
    func checkOpenFile() async {
        guard let access, let path = file?.path, let document = file?.document, conflict == nil else { return }
        guard let disk = try? await access.read(path), file?.document === document else { return }
        guard disk.text != document.text, disk.text != document.savedText else { return }
        if document.status == .saved {
            document.reload(disk)
        } else {
            document.isHeld = true
            conflict = disk
        }
    }

    /// Keeps the text here and saves it over the other one, which is kept as a version.
    func keepMine() async {
        guard let theirs = conflict, let path = file?.path, let document = file?.document else { return }
        history.record(theirs.text, of: historyKey(path), reason: .discarded)
        conflict = nil
        document.isHeld = false
        await document.flush()
    }

    /// Shows the other text; the unsaved text here is kept as a version.
    func useTheirs() {
        guard let theirs = conflict, let path = file?.path, let document = file?.document else { return }
        history.record(document.text, of: historyKey(path), reason: .discarded)
        conflict = nil
        document.isHeld = false
        document.reload(theirs)
    }

    // MARK: History

    struct Version: Identifiable {
        let version: FileVersion
        let text: String
        /// Compared with the current text: what restoring it brings back and takes away.
        let changes: LineChanges
        var id: UUID { version.id }
    }

    /// The open file's versions that differ from its current text, newest first.
    func versions() -> [Version] {
        guard let path = file?.path, let current = file?.document?.text else { return [] }
        let key = historyKey(path)
        return history.versions(of: key).compactMap { version in
            guard let text = history.text(of: version, of: key), text != current else { return nil }
            return Version(version: version, text: text, changes: LineChanges(from: current, to: text))
        }
    }

    /// The open file's edits since it was opened.
    var canRevert: Bool {
        guard let document = file?.document else { return false }
        return document.text != document.openedText
    }

    /// Back to the text from when the file was opened.
    func revert() async {
        guard let opened = file?.document?.openedText else { return }
        await restore(opened)
    }

    /// Replaces the open file's text, keeping the current text as a version first, so it can
    /// be restored in turn.
    func restore(_ text: String) async {
        guard let path = file?.path, let document = file?.document, document.text != text else { return }
        history.record(document.text, of: historyKey(path), reason: .beforeRestore)
        await document.replace(with: text)
    }

    /// Deletes the open file, keeping its text for Recently Deleted, then opens the most
    /// recent other file.
    func delete() async throws {
        guard let access, let current = file else { return }
        current.document?.stop()
        watch?.stop()
        if let text = current.document?.text { history.record(text, of: historyKey(current.path), reason: .deleted) }
        try await access.delete(current.path)
        file = nil
        state.file = nil
        state.recent = RecentItems(paths: state.recent.paths.filter { $0 != current.path })
        await refresh()
        if let next = recent.first { await openFile(next) } else { save() }
    }

    struct DeletedFile: Identifiable, Equatable {
        let path: String
        let date: Date
        let text: String
        var id: String { path }
    }

    /// Files of this folder with history that no longer exist, most recently changed first.
    func deletedFiles() -> [DeletedFile] {
        guard let folder else { return [] }
        let prefix = folder.path + "/"
        let existing = Set(files)
        return history.files().compactMap { key -> DeletedFile? in
            guard key.hasPrefix(prefix) else { return nil }
            let path = String(key.dropFirst(prefix.count))
            guard !existing.contains(path), let newest = history.versions(of: key).first,
                  let text = history.text(of: newest, of: key) else { return nil }
            return DeletedFile(path: path, date: newest.date, text: text)
        }
        .sorted { $0.date > $1.date }
    }

    /// Brings a deleted file back where it was ("name (restored).md" if that name is taken
    /// now), and opens it.
    func restoreDeleted(_ deleted: DeletedFile) async throws {
        guard let access else { return }
        let taken = Set(files)
        var path = deleted.path
        if taken.contains(path) {
            let folder = (path as NSString).deletingLastPathComponent
            let name = (path as NSString).lastPathComponent
            let ext = (name as NSString).pathExtension
            let restored = (name as NSString).deletingPathExtension + " (restored)" + (ext.isEmpty ? "" : "." + ext)
            path = Self.join(folder, FileNaming.freeName(restored) { taken.contains(Self.join(folder, $0)) })
        }
        try await access.write(TextFile(text: deleted.text), to: path)
        await refresh()
        await openFile(path)
    }

    // MARK: Drawer

    func toggle(_ folder: String) {
        if state.expanded.contains(folder) { state.expanded.remove(folder) } else { state.expanded.insert(folder) }
        save()
    }

    /// Files matching a fuzzy `query`, Recent first, with the matched letters.
    func filter(_ query: String) -> [FileMatch] {
        finder.search(query, in: files, pinned: state.recent.paths.filter(Set(files).contains), limit: 50)
    }

    // MARK: Saving

    /// The editor's caret or scroll moved. Kept with the rest of the state on `flush()`.
    func editorMoved(caret: Int, scroll: Double) {
        state.caret = caret
        state.scroll = scroll
    }

    /// Saves the open file's edits and the app state now (the app is leaving the screen).
    func flush() async {
        save()
        await file?.document?.flush()
        findVoiceNote()
    }

    private func save() {
        memory.save(state)
    }

    private static func join(_ folder: String, _ name: String) -> String {
        folder.isEmpty ? name : folder + "/" + name
    }
}
