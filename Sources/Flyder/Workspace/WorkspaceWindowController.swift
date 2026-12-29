import AppKit
import FlyderCore

@MainActor
protocol WorkspaceWindowDelegate: AnyObject {
    /// Something worth saving in the session changed.
    func workspaceDidChange(_ workspace: WorkspaceWindowController)
    /// `watchedPaths` changed.
    func workspaceDidChangeWatchedPaths(_ workspace: WorkspaceWindowController)
    /// Closing the last visible window hides Flyder instead (F4).
    func workspaceShouldHideInsteadOfClosing(_ workspace: WorkspaceWindowController) -> Bool
    func workspaceRequestsHide(_ workspace: WorkspaceWindowController)
    func workspaceDidClose(_ workspace: WorkspaceWindowController)
    func workspace(_ workspace: WorkspaceWindowController, didOpen path: String)
    /// Files or folders were dropped on the window.
    func workspace(_ workspace: WorkspaceWindowController, didReceiveDrop paths: [String])
    /// A file or folder was renamed or moved, in Flyder or outside it; every window updates its tabs.
    func workspace(_ workspace: WorkspaceWindowController, didMove source: String, to destination: String)
    /// A file or folder was moved to the Trash in Flyder.
    func workspace(_ workspace: WorkspaceWindowController, didTrash path: String)
}

/// One window: a folder or loose files, shown as tabs (F7). It puts together the tabs
/// (`OpenTabs`), the file tree (`FileTreeController`), saving (`SaveFlow`), the palette and
/// the folder search, and keeps them in step with each other and the disk.
@MainActor
final class WorkspaceWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    let id: UUID
    /// Changes when the folder is renamed or moved outside Flyder (F23).
    var folder: String? { folderTracker?.folder }
    private let tabs: OpenTabs
    private let workspaceView = WorkspaceView()
    private let palette: Palette
    /// Folder windows only.
    private let fileTree: FileTreeController?
    private var folderTracker: FolderTracker?
    private let fileActions: FileActions
    private let fileSystem: FileSystem
    private let history: HistoryWriter
    private let searcher: ContentSearcher
    /// Created on first use, so they cost nothing at launch.
    private var folderSearch: FolderSearch?
    private var fileFind: FileFind?
    private let dialogs = SheetDialogs()
    private lazy var saving = makeSaveFlow()
    /// The tab the "Changed on disk" bar is for.
    private var barTabID: UUID?
    /// Set once the user confirmed closing, so the close isn't checked again.
    private var isCloseConfirmed = false
    weak var delegate: WorkspaceWindowDelegate?
    /// Settings from the config file (F32). Changing it applies to every open tab.
    var config: Config {
        didSet {
            tabs.editor = config.editor
            fileTree?.index.includeIgnored = config.includeIgnoredFiles
            workspaceView.showStatusBar(config.statusBar)
            if config.appearance != oldValue.appearance {
                applyAppearance()
                workspaceView.redrawForAppearanceChange()
            }
        }
    }

    init(
        session: WindowSession, config: Config, fileLister: FileLister, fileMatcher: FileMatcher,
        fileSystem: FileSystem, searcher: ContentSearcher, store: SessionStore, unsavedFiles: UnsavedFiles, history: HistoryWriter
    ) {
        id = session.id
        self.config = config
        self.fileSystem = fileSystem
        self.history = history
        self.searcher = searcher
        palette = Palette(fileMatcher: fileMatcher)
        let fileActions = FileActions(fileSystem: fileSystem, dialogs: dialogs)
        self.fileActions = fileActions
        tabs = OpenTabs(
            session: session, editor: config.editor, fileSystem: fileSystem, store: store, unsavedFiles: unsavedFiles, history: history
        )
        folderTracker = session.folder.map { FolderTracker(folder: $0, in: fileSystem) }
        fileTree = session.folder.map {
            FileTreeController(folder: $0, session: session.sidebar, lister: fileLister, actions: fileActions, fileSystem: fileSystem)
        }
        fileTree?.index.includeIgnored = config.includeIgnoredFiles
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .clear
        window.minSize = NSSize(width: 360, height: 240)
        window.contentView = workspaceView
        if let frame = session.frame, frame.count == 4 {
            window.setFrame(NSRect(x: frame[0], y: frame[1], width: frame[2], height: frame[3]), display: false)
        } else {
            Self.placeOnScreen(window)
        }
        super.init(window: window)
        window.delegate = self
        dialogs.window = window
        fileActions.onMoved = { [weak self] in self?.didMove($0, to: $1) }
        fileActions.onTrashed = { [weak self] in self?.didTrash($0) }
        workspaceView.onDropPaths = { [weak self] paths in
            guard let self else { return }
            delegate?.workspace(self, didReceiveDrop: paths)
        }
        let tabBar = workspaceView.tabBar
        tabBar.onSelect = { [weak self] in self?.activate($0) }
        tabBar.onClose = { [weak self] in self?.closeTab($0) }
        tabBar.onPromote = { [weak self] in
            self?.tabs.list.promote($0)
            self?.refresh()
        }
        tabBar.onMove = { [weak self] id, index in
            self?.tabs.list.move(id, to: index)
            self?.refresh()
        }
        tabs.onChange = { [weak self] in self?.refresh() }
        tabs.onEdit = { [weak self] in
            guard let self else { return }
            delegate?.workspaceDidChange(self)
        }
        tabs.onSelectionChange = { [weak self] id in
            if self?.tabs.list.activeID == id { self?.updateStatusBar() }
        }
        tabs.onLoad = { [weak self] in self?.didLoad($0, error: $1) }
        workspaceView.showStatusBar(config.statusBar)
        applyAppearance()
        setUpFileTree()
        if folderTracker?.isGone == true { fileTree?.setFolderGone(true) }
        showActive()
    }

    /// Where a new window goes on the current screen.
    static func placeOnScreen(_ window: NSWindow) {
        if let screen = NSScreen.main?.visibleFrame { window.setFrame(defaultFrame(on: screen), display: false) }
    }

    /// A new window covers most of the screen, centered, so there's room for the sidebar and the text.
    static func defaultFrame(on screen: NSRect) -> NSRect {
        let size = NSSize(width: (screen.width * 0.8).rounded(), height: (screen.height * 0.85).rounded())
        return NSRect(
            x: (screen.midX - size.width / 2).rounded(), y: (screen.midY - size.height / 2).rounded(),
            width: size.width, height: size.height
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func setUpFileTree() {
        guard let fileTree else { return }
        workspaceView.setSidebar(fileTree.view)
        showSidebar()
        fileTree.open = { [weak self] path, preview in try self?.open(path: path, preview: preview) }
        fileTree.onChange = { [weak self] in
            guard let self else { return }
            delegate?.workspaceDidChange(self)
        }
        fileTree.presentError = { [weak self] in self?.dialogs.show($0) }
        workspaceView.onSidebarResize = { [weak self] in self?.fileTree?.resized(to: $0) }
        fileTree.reload()
    }

    private func showSidebar() {
        guard let fileTree else { return }
        workspaceView.showSidebar(width: fileTree.state.isVisible ? fileTree.state.width : nil)
    }

    private func makeSaveFlow() -> SaveFlow {
        let saving = SaveFlow(tabs: tabs, dialogs: dialogs, fileSystem: fileSystem) { [weak self] in self?.folder }
        saving.didSave = { [weak self] _, newPath in
            guard let self else { return }
            if let newPath {
                fileTree?.reload()
                delegate?.workspace(self, didOpen: newPath)
            }
            refresh()
        }
        return saving
    }

    // MARK: Files moved or trashed (F23, F26)

    private func didMove(_ source: String, to destination: String) {
        delegate?.workspace(self, didMove: source, to: destination)
    }

    private func didTrash(_ path: String) {
        delegate?.workspace(self, didTrash: path)
    }

    /// Tabs and the tree follow a renamed file, or files inside a renamed folder (from any window).
    func pathDidMove(from source: String, to destination: String) {
        tabs.pathDidMove(from: source, to: destination)
        fileTree?.pathDidMove(from: source, to: destination)
        refresh()
    }

    /// Unlike Cmd+W on the last tab, this never closes the window.
    func pathWasTrashed(_ trashed: String) {
        tabs.pathWasTrashed(trashed)
        fileTree?.pathWasTrashed(trashed)
        showActive()
    }

    // MARK: Changes on disk (F23)

    /// Folders to watch: the window's folder, and the folders of files open outside it.
    private(set) var watchedPaths: Set<String> = []

    private func updateWatchedPaths() {
        var paths = Set(folder.map { [$0] } ?? [])
        for path in tabs.list.tabs.compactMap(\.path) where folder.flatMap({ DisplayPath.relative(path, to: $0) }) == nil {
            paths.insert((path as NSString).deletingLastPathComponent)
        }
        guard paths != watchedPaths else { return }
        watchedPaths = paths
        delegate?.workspaceDidChangeWatchedPaths(self)
    }

    /// Something changed inside the given folders (from the file watcher).
    func diskDidChange(in changed: [String]) {
        checkDisk()
        guard let folder else { return }
        // Not `resolvingSymlinksInPath`: it drops "/private" (/tmp, /var), which file events keep.
        let real = realpath(folder, nil).map { path in
            defer { free(path) }
            return String(cString: path)
        } ?? folder
        // Git's own bookkeeping changes all the time and never shows in the tree.
        if changed.contains(where: { DisplayPath.relative($0, to: real) != nil && !$0.contains("/.git/") && !$0.hasSuffix("/.git") }) {
            fileTree?.reload()
        }
    }

    /// Catches up with changes made outside Flyder: files edited, renamed, moved or
    /// deleted, and the window's folder renamed, moved or deleted.
    func checkDisk() {
        checkFolder()
        for move in tabs.checkFiles() { didMove(move.from, to: move.to) }
        refresh()
    }

    private func checkFolder() {
        guard let tracker = folderTracker else { return }
        var checked = tracker
        let change = checked.check(in: fileSystem)
        folderTracker = checked
        switch change {
        case .moved(let source):
            // The window follows its folder: title, tree, tabs, search and session.
            fileTree?.folderDidMove(to: checked.folder)
            fileTree?.setFolderGone(false)
            didMove(source, to: checked.folder)
        case .goneChanged:
            fileTree?.setFolderGone(checked.isGone)
        case nil:
            break
        }
    }

    /// The "Changed on disk" bar, when the active tab has a conflict.
    private func updateChangedBar() {
        guard let tab = tabs.list.active, tabs.hasConflict(tab.id), let document = tabs.document(tab.id) else {
            barTabID = nil
            return workspaceView.showBar(nil)
        }
        guard barTabID != tab.id else { return }
        barTabID = tab.id
        let bar = ChangedOnDiskBar(fileName: document.title)
        bar.onReload = { [weak self] in self?.resolveConflict(tab.id, reload: true) }
        bar.onKeepMine = { [weak self] in self?.resolveConflict(tab.id, reload: false) }
        workspaceView.showBar(bar)
    }

    private func resolveConflict(_ id: UUID, reload: Bool) {
        do { try tabs.resolveConflict(id, reload: reload) } catch { dialogs.show(error) }
        refresh()
        tabs.document(id)?.engine.focus()
    }

    // MARK: Find in the active file (F21)

    @objc func findInFile(_ sender: Any?) { usedFileFind().open() }
    @objc func replaceInFile(_ sender: Any?) { usedFileFind().open(replacing: true) }
    @objc func findNext(_ sender: Any?) { usedFileFind().move(.next) }
    @objc func findPrevious(_ sender: Any?) { usedFileFind().move(.previous) }
    @objc func useSelectionForFind(_ sender: Any?) { usedFileFind().useSelection() }

    /// Escape in the editor closes the find bar, like VS Code.
    override func cancelOperation(_ sender: Any?) { fileFind?.close() }

    private func usedFileFind() -> FileFind {
        if let fileFind { return fileFind }
        let find = FileFind()
        find.changeLayout = { [weak self, unowned find] change in
            self?.keepingTextInPlace {
                change()
                self?.workspaceView.showFindBar(find.isOpen ? find.bar : nil)
            }
        }
        find.attach(to: activeDocument?.engine)
        fileFind = find
        return find
    }

    /// Runs `change`, which makes the editor taller or shorter from its top, without moving the
    /// text on screen. At the top of the file the text moves instead, so its first lines are never covered.
    private func keepingTextInPlace(_ change: () -> Void) {
        guard let engine = activeDocument?.engine else { return change() }
        let (scrollY, height) = (engine.scrollY, engine.view.frame.height)
        change()
        workspaceView.layoutSubtreeIfNeeded()
        if scrollY > 0 { engine.scrollY = max(scrollY + height - engine.view.frame.height, 0) }
    }

    // MARK: Folder search (F28)

    /// Cmd+Shift+F: opens the search panel, starting with the selected text.
    @objc func findInFolder(_ sender: Any?) {
        guard let index = fileTree?.index else { return }
        let search = folderSearch ?? makeFolderSearch(in: index)
        workspaceView.showRightPanel(search.view)
        search.view.focus(selection: activeDocument?.engine.selectedText ?? "")
    }

    private func makeFolderSearch(in index: FolderIndex) -> FolderSearch {
        let search = FolderSearch(searcher: searcher, index: index)
        // Only files the search covers: the folder index skips gitignored ones like rg does.
        search.unsavedFiles = { [weak self, index] in
            guard let self else { return [:] }
            let searchable = Set(index.files)
            var unsaved: [String: String] = [:]
            for document in tabs.documents where document.isDirty {
                guard let path = document.url?.path, let relative = index.relativePath(of: path), searchable.contains(relative) else { continue }
                unsaved[relative] = document.engine.text
            }
            return unsaved
        }
        search.view.onOpenMatch = { [weak self] path, match in
            guard let self else { return }
            do {
                try open(path: index.absolutePath(of: path), preview: true)
            } catch {
                dialogs.show(error)
                return
            }
            reveal(line: match.line, characters: match.ranges.first ?? 0..<0)
        }
        search.view.onClose = { [weak self] in
            guard let self else { return }
            workspaceView.showRightPanel(nil)
            activeDocument?.engine.focus()
        }
        folderSearch = search
        return search
    }

    // MARK: Sidebar and focus

    /// Cmd+B (F25), folder windows only.
    @objc func toggleFolderSidebar(_ sender: Any?) {
        fileTree?.toggle()
        showSidebar()
    }

    /// Cmd+Shift+E, like VS Code: shows the sidebar if it's hidden and moves the keyboard to it.
    @objc func focusSidebar(_ sender: Any?) {
        guard let fileTree else { return }
        if !fileTree.state.isVisible { toggleFolderSidebar(sender) }
        fileTree.focus()
    }

    /// Cmd+E: moves the keyboard to the active tab's editor.
    @objc func focusEditor(_ sender: Any?) {
        guard let tab = tabs.list.active else { return }
        if let view = tabs.unsupportedView(tab.id) { window?.makeFirstResponder(view) } else { tabs.document(tab.id)?.engine.focus() }
    }

    // MARK: Active file actions (F26)

    /// What these commands act on: the tree's selection while the tree has the keyboard,
    /// otherwise the active tab's file, like VS Code.
    private var actionPath: String? { fileTree?.focusedPath ?? tabs.list.active?.path }

    /// Opt+Cmd+R, like VS Code.
    @objc func revealActiveFileInFinder(_ sender: Any?) {
        actionPath.map(fileActions.revealInFinder)
    }

    /// Opt+Cmd+C, like VS Code.
    @objc func copyActivePath(_ sender: Any?) {
        actionPath.map(fileActions.copyToClipboard)
    }

    /// Opt+Shift+Cmd+C, like VS Code: relative to the folder ("." for the folder itself), or
    /// the full path outside it.
    @objc func copyActiveRelativePath(_ sender: Any?) {
        guard let path = actionPath else { return }
        fileActions.copyToClipboard(path == folder ? "." : folder.flatMap { DisplayPath.relative(path, to: $0) } ?? path)
    }

    /// F2, like VS Code's rename in the explorer: in the tree's row when it shows the file.
    @objc func renameActiveFile(_ sender: Any?) {
        guard let path = actionPath, fileTree?.beginRename(path) != true else { return }
        fileActions.rename(path)
    }

    /// Moves the file anywhere by editing its full path, so it can be done from the keyboard.
    @objc func moveActiveFile(_ sender: Any?) {
        guard let path = actionPath else { return }
        fileActions.move(path)
    }

    /// No shortcut: Cmd+Delete deletes to the line start in the editor (it trashes in the tree).
    @objc func trashActiveFile(_ sender: Any?) {
        guard let path = actionPath else { return }
        fileActions.trash(path)
    }

    /// Cmd+Option+N, like VS Code's "New File...": picks a folder (the active file's, the last
    /// one used, the root, then any), then asks for the name.
    @objc func newFileInFolder(_ sender: Any?) {
        guard let fileTree else { return }
        let rows = fileTree.newFileTargets(activeFile: tabs.list.active?.path).map { target in
            let detail = switch target.kind {
            case .activeFileFolder: "current file's folder"
            case .lastUsed: "last used"
            case .root: "root folder"
            case .folder: ""
            }
            // "/" is the root, so it can't be mistaken for a folder with the root's name.
            return PaletteView.Row(title: "/" + target.folder, detail: detail) { [weak fileTree] in
                fileTree?.createFile(in: target.folder)
            }
        }
        palette.choose(
            rows, searchable: rows.filter { $0.detail.isEmpty }, placeholder: "Pick the folder for the new file (its name comes next)", over: workspaceView,
            didClose: { [weak self] in self?.focusEditor(nil) }
        )
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(findInFolder(_:)), #selector(newFileInFolder(_:)), #selector(focusSidebar(_:)):
            return fileTree != nil
        case #selector(findInFile(_:)), #selector(replaceInFile(_:)), #selector(findNext(_:)), #selector(findPrevious(_:)):
            return activeDocument != nil
        case #selector(useSelectionForFind(_:)):
            return activeDocument?.engine.selectedText.isEmpty == false
        case #selector(revealActiveFileInFinder(_:)), #selector(copyActivePath(_:)), #selector(copyActiveRelativePath(_:)),
             #selector(renameActiveFile(_:)), #selector(moveActiveFile(_:)), #selector(trashActiveFile(_:)):
            return actionPath != nil
        case #selector(showFileHistory(_:)):
            return activeDocument?.url != nil
        case #selector(toggleFolderSidebar(_:)):
            menuItem.title = fileTree?.state.isVisible == true ? "Hide Sidebar" : "Show Sidebar"
            return fileTree != nil
        default:
            return true
        }
    }

    // MARK: Session (F2, F3)

    /// Unsaved untitled text exists nowhere else, so this window is kept when Flyder opens other paths.
    var hasUnsavedUntitledText: Bool { tabs.hasUnsavedUntitledText }

    /// The window's session. Unsaved text that changed since its last backup is added to `backups`,
    /// and files' unsaved text goes to `unsavedFiles`.
    func session(backups: inout [UUID: String]) -> WindowSession {
        let frame = window?.frame ?? .zero
        return WindowSession(
            id: id,
            folder: folder,
            frame: [frame.origin.x, frame.origin.y, frame.width, frame.height],
            tabs: tabs.list,
            tabStates: tabs.session(backups: &backups),
            sidebar: fileTree?.state,
            recentPaths: tabs.recentPaths
        )
    }

    // MARK: Opening

    /// Opens `path` as a tab (or focuses its tab). Throws if the file can't be read.
    func open(path: String, preview: Bool = false) throws {
        try tabs.open(path: path, preview: preview)
        delegate?.workspace(self, didOpen: path)
        showActive()
    }

    func newUntitledTab() {
        tabs.openUntitled()
        showActive()
    }

    func activate(_ id: UUID) {
        tabs.list.activate(id)
        showActive()
    }

    func contains(path: String) -> Bool { tabs.tab(showing: path) != nil }

    /// Shows `error` on this window, like its own errors.
    func show(_ error: Error) { dialogs.show(error) }

    // MARK: Showing

    private var activeDocument: Document? { tabs.list.activeID.flatMap(tabs.document) }

    private let emptyEditor = EmptyEditorView()
    private let loadingView = LoadingView()
    /// Where to go in a tab still loading, once its text is there (Cmd+P "name:12", folder search).
    private var pendingReveal: (id: UUID, line: Int, characters: Range<Int>)?

    /// What a window without tabs suggests, with the shortcuts the menus have now (the config can change them).
    private var emptyHints: [EmptyEditorView.Hint] {
        var actions = [#selector(goToFile(_:))]
        if fileTree != nil { actions.append(#selector(findInFolder(_:))) }
        actions += [#selector(AppDelegate.newTab(_:)), #selector(AppDelegate.openDocument(_:)), #selector(showCommandPalette(_:))]
        return actions.compactMap { MenuCommands.item(for: $0, in: NSApp.mainMenu) }.map { item in
            var title = item.title
            if title.hasSuffix("...") { title.removeLast(3) }
            return EmptyEditorView.Hint(title: title, shortcut: MenuCommands.shortcut(of: item))
        }
    }

    private func showActive() {
        showActiveTab()
        fileFind?.attach(to: activeDocument?.engine)
    }

    private func showActiveTab() {
        guard let tab = tabs.list.active else {
            emptyEditor.show(emptyHints)
            workspaceView.showEditor(emptyEditor)
            return refresh()
        }
        switch tabs.show(tab.id) {
        case .unsupported(let view):
            workspaceView.showEditor(view)
            window?.makeFirstResponder(view)
        case .loading:
            workspaceView.showEditor(loadingView)
            window?.makeFirstResponder(loadingView)
        case .document(let document, let restored):
            workspaceView.showEditor(document.engine.view)
            // After it's in the window: scrolling needs its size.
            if let restored {
                document.engine.selection = restored.selection
                document.engine.scrollY = restored.scrollY
            }
            document.engine.focus()
        case nil:
            // Its file is gone and nothing was unsaved: the tab was closed.
            return showActiveTab()
        }
        refresh()
    }

    /// Selects `characters` on `line` of the active file (past the end: the last line), now or
    /// once it has loaded.
    private func reveal(line: Int, characters: Range<Int> = 0..<0) {
        guard let document = activeDocument else {
            pendingReveal = tabs.list.activeID.map { ($0, line, characters) }
            return
        }
        document.engine.reveal(line: line, characters: characters)
    }

    /// A tab read in the background is ready, or couldn't be read and was closed.
    private func didLoad(_ id: UUID, error: Error?) {
        let pending = pendingReveal?.id == id ? pendingReveal : nil
        if pending != nil { pendingReveal = nil }
        guard tabs.list.activeID == id || error != nil else { return refresh() }
        // The keyboard stays where the user put it meanwhile (the sidebar keeps it after a preview).
        let focus = window?.firstResponder
        showActive()
        if focus !== loadingView, let focus, focus !== window { window?.makeFirstResponder(focus) }
        if let pending, tabs.list.activeID == id { reveal(line: pending.line, characters: pending.characters) }
        if let error { dialogs.show(error) }
    }

    private func updateStatusBar() {
        let document = activeDocument
        workspaceView.statusBar.update(
            position: document?.engine.cursor.description, isDirty: document?.isDirty ?? false,
            note: document?.isTooLargeToHighlight == true ? "Highlighting off (large file)" : nil
        )
    }

    private func refresh() {
        let list = tabs.list
        let hints = TabNames.hints(for: list.tabs.map(\.path))
        workspaceView.tabBar.update(zip(list.tabs, hints).map { tab, hint in
            TabBarView.Item(
                id: tab.id,
                title: tabs.title(of: tab),
                hint: hint,
                toolTip: tab.path.map { DisplayPath.string(for: $0, folder: nil) },
                isPreview: tab.isPreview,
                isDeleted: tabs.isDeleted(tab),
                isDirty: tabs.hasUnsaved(tab),
                isActive: tab.id == list.activeID
            )
        })
        // The active file relative to the folder (full path when outside it), then the folder.
        let activeName = list.active.map { tab in tab.path.map { DisplayPath.string(for: $0, folder: folder) } ?? tabs.title(of: tab) }
        let title = [activeName, folder.map { ($0 as NSString).lastPathComponent }]
            .compactMap { $0 }.joined(separator: " - ")
        window?.title = title
        workspaceView.titleBar.title = title
        window?.isDocumentEdited = tabs.isDirty
        fileTree?.reveal(list.active?.path)
        updateChangedBar()
        updateStatusBar()
        updateWatchedPaths()
        delegate?.workspaceDidChange(self)
    }

    private func applyAppearance() {
        workspaceView.apply(config.appearance)
        // In these layouts the sidebar has no card or line below it.
        fileTree?.view.bottomFadeHeight = [.editorCard, .glow].contains(config.appearance.layout) ? 24 : 5
    }

    // MARK: Palette (F27, F31)

    /// Cmd+P: picks a file and opens it as a regular (kept) tab. Typing ">" switches to commands.
    @objc func goToFile(_ sender: Any?) { showPalette(.files) }

    /// Cmd+Shift+P: the palette in command mode.
    @objc func showCommandPalette(_ sender: Any?) { showPalette(.commands) }

    private func showPalette(_ mode: Palette.Mode) {
        palette.show(
            mode,
            over: workspaceView,
            index: fileTree?.index,
            openPaths: tabs.list.tabs.compactMap(\.path),
            // The current file isn't the one you're looking for: the one before it comes first.
            recentPaths: tabs.recentPaths.filter { $0 != tabs.list.active?.path },
            open: { [weak self] path, line in
                guard let self else { return }
                do { try open(path: path) } catch { dialogs.show(error); return }
                if let line { reveal(line: line) }
            },
            goToLine: activeDocument == nil ? nil : { [weak self] line in self?.reveal(line: line) },
            didClose: { [weak self] in self?.activeDocument?.engine.focus() }
        )
    }

    // MARK: File history

    /// The active file's versions from the last week. Choosing one puts its text in the editor
    /// as an unsaved change: Cmd+Z goes back, Cmd+S keeps it.
    @objc func showFileHistory(_ sender: Any?) {
        guard let document = activeDocument, let path = document.url?.path else { return }
        var rows = HistoryRows.versions(of: path, current: document.engine.text, history: history) { [weak document] text in
            document?.engine.replaceAll(with: text)
        }
        if rows.isEmpty { rows = [PaletteView.Row(title: "No other versions from the last 7 days") {}] }
        palette.choose(
            rows, searchable: rows, placeholder: "Restore a version of \(document.title) (Cmd+Z undoes it)", over: workspaceView,
            didClose: { [weak self] in self?.focusEditor(nil) }
        )
    }

    /// Files Flyder saved in the last week that are gone (deleted, or moved outside Flyder).
    /// Choosing one writes its last version back where it was and opens it.
    @objc func restoreDeletedFile(_ sender: Any?) {
        var rows = HistoryRows.deletedFiles(history: history, exists: { [fileSystem] in fileSystem.stamp(of: $0) != nil }) { [weak self] path, text in
            self?.restoreDeleted(path, text: text)
        }
        if rows.isEmpty { rows = [PaletteView.Row(title: "No deleted files saved in the last 7 days") {}] }
        palette.choose(
            rows, searchable: rows, placeholder: "Restore a deleted file (its last version)", over: workspaceView,
            didClose: { [weak self] in self?.focusEditor(nil) }
        )
    }

    private func restoreDeleted(_ path: String, text: String) {
        do {
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
            try open(path: path)
        } catch {
            dialogs.show(error)
        }
    }

    // MARK: Tab actions

    @objc func selectNextTab(_ sender: Any?) { tabs.list.activate(offset: 1); showActive() }
    @objc func selectPreviousTab(_ sender: Any?) { tabs.list.activate(offset: -1); showActive() }
    /// Cmd+1...9: the menu item's tag is the number.
    @objc func selectTabByNumber(_ sender: NSMenuItem) { tabs.list.activate(number: sender.tag); showActive() }
    @objc func moveTabLeft(_ sender: Any?) { tabs.list.moveActive(.left); refresh() }
    @objc func moveTabRight(_ sender: Any?) { tabs.list.moveActive(.right); refresh() }
    @objc func moveTabToFirst(_ sender: Any?) { tabs.list.moveActive(.first); refresh() }
    @objc func moveTabToLast(_ sender: Any?) { tabs.list.moveActive(.last); refresh() }

    @objc func reopenClosedTab(_ sender: Any?) {
        guard tabs.list.reopenClosed() != nil else { return NSSound.beep() }
        showActive()
    }

    /// Cmd+W, like VS Code: closing the last tab leaves the window open and empty;
    /// Cmd+W in an empty window closes the window.
    @objc func closeTab(_ sender: Any?) {
        if let id = tabs.list.activeID { closeTab(id) } else { window?.performClose(nil) }
    }

    func closeTab(_ id: UUID) {
        guard let tab = tabs.list.tabs.first(where: { $0.id == id }) else { return }
        guard tabs.hasUnsaved(tab) else { return remove(id) }
        activate(id)
        Task.immediate {
            if await saving.confirmClosing([id]) { remove(id) }
        }
    }

    private func remove(_ id: UUID) {
        tabs.close(id)
        showActive()
    }

    // MARK: Saving (F5)

    @objc func saveDocument(_ sender: Any?) {
        guard let id = tabs.list.activeID else { return }
        Task.immediate { await saving.save(id) }
    }

    @objc func saveDocumentAs(_ sender: Any?) {
        guard let id = tabs.list.activeID else { return }
        Task.immediate { await saving.saveAs(id) }
    }

    // MARK: Closing

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isCloseConfirmed { return true }
        if delegate?.workspaceShouldHideInsteadOfClosing(self) == true {
            delegate?.workspaceRequestsHide(self)
            return false
        }
        let unsaved = tabs.list.tabs.filter(tabs.hasUnsaved).map(\.id)
        guard !unsaved.isEmpty else { return true }
        // Immediate: the question shows before the next key is handled, as with a plain call.
        Task.immediate {
            guard await saving.confirmClosing(unsaved) else { return }
            // Saved or discarded: the files' unsaved text is no longer kept.
            tabs.forgetUnsavedFiles()
            isCloseConfirmed = true
            sender.performClose(nil)
        }
        return false
    }

    /// Closes without asking to save. Files' unsaved text stays in `unsavedFiles` (F2).
    func discard() {
        isCloseConfirmed = true
        close()
    }

    func windowWillClose(_ notification: Notification) {
        delegate?.workspaceDidClose(self)
    }

    func windowDidResize(_ notification: Notification) { delegate?.workspaceDidChange(self) }
    func windowDidBecomeKey(_ notification: Notification) {
        checkDisk()
        fileTree?.reload()
    }
    func windowDidMove(_ notification: Notification) { delegate?.workspaceDidChange(self) }
}
