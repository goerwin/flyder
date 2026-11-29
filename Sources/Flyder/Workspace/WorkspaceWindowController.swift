import AppKit
import FlyderCore

@MainActor
protocol WorkspaceWindowDelegate: AnyObject {
    /// Something worth saving in the session changed.
    func workspaceDidChange(_ workspace: WorkspaceWindowController)
    /// Closing the last visible window hides Flyder instead (F4).
    func workspaceShouldHideInsteadOfClosing(_ workspace: WorkspaceWindowController) -> Bool
    func workspaceRequestsHide(_ workspace: WorkspaceWindowController)
    func workspaceDidClose(_ workspace: WorkspaceWindowController)
    func workspace(_ workspace: WorkspaceWindowController, didOpen path: String)
    /// Files or folders were dropped on the window.
    func workspace(_ workspace: WorkspaceWindowController, didReceiveDrop paths: [String])
    /// A file or folder was renamed from the sidebar; every window updates its tabs.
    func workspace(_ workspace: WorkspaceWindowController, didMove source: String, to destination: String)
    /// A file or folder was moved to the Trash from the sidebar.
    func workspace(_ workspace: WorkspaceWindowController, didTrash path: String)
}

/// One window: a folder or loose files, shown as tabs (F7).
@MainActor
final class WorkspaceWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    let id: UUID
    /// Changes when the folder is renamed or moved outside Flyder (F23).
    private(set) var folder: String?
    private(set) var tabs: TabList
    private var documents: [UUID: Document] = [:]
    /// Session state of tabs not loaded yet. Tabs load lazily when activated (F3, speed).
    private var pendingStates: [UUID: TabSession]
    private let workspaceView = WorkspaceView()
    private let palette: Palette
    /// Folder windows only.
    private let folderIndex: FolderIndex?
    private let fileTree: FileTreeView?
    /// Files shown in this window, most recent first, for Cmd+P.
    private var recentPaths: [String] = []
    /// The folder "New File..." used last (relative; "" is the root).
    private var lastNewFileFolder: String?
    /// Tabs showing a file that isn't text (an image, a PDF...).
    private var unsupported: [UUID: UnsupportedFileView] = [:]
    private var sidebarState: SidebarSession
    private let fileActions: FileActions
    /// Reads the backups of unsaved text restored from the session (F2).
    private let store: SessionStore
    private let unsavedFiles: UnsavedFiles
    private let fileSystem: FileSystem
    /// What each tab's file looked like on disk when last loaded, saved or checked (F23).
    private var stamps: [UUID: FileStamp] = [:]
    private var folderStamp: FileStamp?
    private var isFolderGone = false
    /// Tabs with unsaved changes whose file changed on disk: they show "Reload / Keep Mine".
    private var conflicts: Set<UUID> = []
    private var barTabID: UUID?
    private let searcher: ContentSearcher
    /// Created on first use, so it costs nothing at launch.
    private var folderSearch: FolderSearch?
    /// Open files that were moved to the Trash but have unsaved changes; saving recreates them.
    private var deletedPaths: Set<String> = []
    /// Set once the user confirmed closing, so the close isn't checked again.
    private var isCloseConfirmed = false
    weak var delegate: WorkspaceWindowDelegate?
    /// Settings from the config file (F32). Changing it applies to every open tab.
    var config: Config {
        didSet {
            if config.editor != oldValue.editor { documents.values.forEach { $0.engine.apply(config.editor.settings) } }
            folderIndex?.includeIgnored = config.includeIgnoredFiles
            folderSearch?.includeIgnored = config.includeIgnoredFiles
            workspaceView.showStatusBar(config.statusBar)
            if config.appearance != oldValue.appearance {
                applyAppearance()
                workspaceView.redrawForAppearanceChange()
            }
        }
    }

    init(
        session: WindowSession, config: Config, fileLister: FileLister, fileMatcher: FileMatcher,
        fileSystem: FileSystem, searcher: ContentSearcher, store: SessionStore, unsavedFiles: UnsavedFiles
    ) {
        self.config = config
        self.store = store
        self.unsavedFiles = unsavedFiles
        palette = Palette(fileMatcher: fileMatcher)
        fileActions = FileActions(fileSystem: fileSystem)
        self.fileSystem = fileSystem
        folderStamp = session.folder.flatMap(fileSystem.stamp)
        self.searcher = searcher
        folderIndex = session.folder.map { FolderIndex(folder: $0, lister: fileLister) }
        folderIndex?.includeIgnored = config.includeIgnoredFiles
        sidebarState = session.sidebar ?? SidebarSession()
        let expanded = Set(sidebarState.expanded)
        fileTree = session.folder.map { FileTreeView(folder: $0, expanded: expanded) }
        id = session.id
        folder = session.folder
        tabs = session.tabs
        pendingStates = session.tabStates
        recentPaths = session.recentPaths ?? []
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
            window.center()
        }
        super.init(window: window)
        window.delegate = self
        workspaceView.onDropPaths = { [weak self] paths in
            guard let self else { return }
            delegate?.workspace(self, didReceiveDrop: paths)
        }
        let tabBar = workspaceView.tabBar
        tabBar.onSelect = { [weak self] in self?.activate($0) }
        tabBar.onClose = { [weak self] in self?.closeTab($0) }
        tabBar.onPromote = { [weak self] in self?.promote($0) }
        tabBar.onMove = { [weak self] id, index in
            self?.tabs.move(id, to: index)
            self?.refresh()
        }
        workspaceView.showStatusBar(config.statusBar)
        applyAppearance()
        setUpSidebar()
        if folder != nil, folderStamp == nil { setFolderGone(true) }
        if let active = tabs.active { activate(active.id) }
        refresh()
    }

    private func setUpSidebar() {
        guard let fileTree, let folderIndex else { return }
        workspaceView.setSidebar(fileTree)
        workspaceView.showSidebar(width: sidebarState.isVisible ? sidebarState.width : nil)
        fileTree.onOpen = { [weak self] path, preview in
            guard let self else { return }
            let clickTime = SwitchBenchmark.eventTime
            defer { SwitchBenchmark.markShown(since: clickTime) }
            do {
                try open(path: folderIndex.absolutePath(of: path), preview: preview)
                // A single click previews and keeps the keyboard in the tree, like VS Code.
                if preview { fileTree.focus() }
            } catch {
                presentError(error)
            }
        }
        fileTree.onExpandedChange = { [weak self] in
            guard let self else { return }
            sidebarState.expanded = fileTree.expanded.sorted()
            delegate?.workspaceDidChange(self)
        }
        fileTree.onFileAction = { [weak self] action in self?.perform(action, in: folderIndex) }
        fileTree.onMove = { [weak self] path, folder in
            guard let self, let window else { return false }
            let target = folder.isEmpty ? folderIndex.folder : folderIndex.absolutePath(of: folder)
            return fileActions.move(folderIndex.absolutePath(of: path), into: target, window: window) { source, destination in
                moved(source, to: destination)
            }
        }
        fileTree.onRename = { [weak self] path, name in
            guard let self, let window else { return nil }
            var renamed: String?
            fileActions.rename(folderIndex.absolutePath(of: path), to: name, window: window) { source, destination in
                renamed = folderIndex.relativePath(of: destination)
                moved(source, to: destination)
            }
            return renamed
        }
        fileTree.readFolder = { [fileSystem] folder in
            fileSystem.contents(of: folder.isEmpty ? folderIndex.folder : folderIndex.absolutePath(of: folder))
        }
        workspaceView.onSidebarResize = { [weak self] width in
            guard let self else { return }
            sidebarState.width = width
            delegate?.workspaceDidChange(self)
        }
        if sidebarState.isVisible { reloadSidebar() }
    }

    /// Lists the folder again and redraws the tree: when something changes on disk,
    /// the window becomes active, or the sidebar is shown.
    private func reloadSidebar() {
        guard let fileTree, let folderIndex, sidebarState.isVisible, !isFolderGone else { return }
        Task {
            let files = await folderIndex.refresh()
            let tree = await Task.detached { FileTree.build(from: files) }.value
            fileTree.show(tree)
        }
    }

    private func perform(_ action: FileTreeView.FileAction, in index: FolderIndex) {
        guard let window else { return }
        func absolute(_ relative: String) -> String { relative.isEmpty ? index.folder : index.absolutePath(of: relative) }
        switch action {
        case .newFile(let folder):
            createFile(in: folder, index: index)
        case .newFolder(let folder):
            fileActions.newFolder(in: absolute(folder), window: window) { [weak self] _ in self?.reloadSidebar() }
        case .revealInFinder(let path):
            fileActions.revealInFinder(absolute(path))
        case .copyPath(let path):
            fileActions.copyToClipboard(absolute(path))
        case .copyRelativePath(let path):
            fileActions.copyToClipboard(path.isEmpty ? "." : path)
        case .duplicate(let path, let isFolder):
            fileActions.duplicate(absolute(path), window: window) { [weak self] copy in
                guard let self else { return }
                reloadSidebar()
                if !isFolder {
                    do { try open(path: copy) } catch { presentError(error) }
                }
            }
        case .rename(let path):
            rename(absolute(path), window: window)
        case .trash(let path):
            trash(absolute(path), window: window)
        }
    }

    /// In place in the tree when the file shows there, like Cursor; otherwise in a sheet.
    private func rename(_ path: String, window: NSWindow) {
        if sidebarState.isVisible, let relative = folderIndex?.relativePath(of: path), fileTree?.beginRename(relative) == true { return }
        fileActions.rename(path, window: window) { [weak self] source, destination in self?.moved(source, to: destination) }
    }

    private func moved(_ source: String, to destination: String) {
        if let from = folderIndex?.relativePath(of: source), let to = folderIndex?.relativePath(of: destination) {
            fileTree?.pathDidMove(from: from, to: to)
        }
        delegate?.workspace(self, didMove: source, to: destination)
        reloadSidebar()
    }

    private func trash(_ path: String, window: NSWindow) {
        fileActions.trash(path, window: window) { [weak self] path in
            guard let self else { return }
            delegate?.workspace(self, didTrash: path)
            reloadSidebar()
        }
    }

    // MARK: Changes on disk (F23)

    /// Folders to watch: the window's folder, and the folders of files open outside it.
    var watchedPaths: Set<String> {
        var paths = Set(folder.map { [$0] } ?? [])
        for path in tabs.tabs.compactMap(\.path) where folder.flatMap({ DisplayPath.relative(path, to: $0) }) == nil {
            paths.insert((path as NSString).deletingLastPathComponent)
        }
        return paths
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
            reloadSidebar()
        }
    }

    /// Catches up with changes made outside Flyder: files edited, renamed, moved or
    /// deleted, and the window's folder renamed, moved or deleted.
    func checkDisk() {
        checkFolder()
        for tab in tabs.tabs {
            if let path = tab.path { checkFile(of: tab, at: path) }
        }
        refresh()
    }

    private func checkFolder() {
        guard let folder else { return }
        guard let known = folderStamp else {
            folderStamp = fileSystem.stamp(of: folder)
            return setFolderGone(folderStamp == nil)
        }
        switch DiskCheck.change(of: folder, known: known, in: fileSystem) {
        case .unchanged:
            setFolderGone(false)
        case .modified(let stamp):
            folderStamp = stamp
            setFolderGone(false)
        case .moved(let destination):
            folderDidMove(to: destination)
        case .deleted:
            setFolderGone(true)
        }
    }

    /// The window follows its folder: title, sidebar, tabs and session.
    private func folderDidMove(to destination: String) {
        guard let source = folder else { return }
        folder = destination
        folderIndex?.folder = destination
        folderSearch?.folder = destination
        fileTree?.title = (destination as NSString).lastPathComponent
        folderStamp = fileSystem.stamp(of: destination)
        setFolderGone(false)
        pathDidMove(from: source, to: destination)
        reloadSidebar()
    }

    private func setFolderGone(_ gone: Bool) {
        guard gone != isFolderGone else { return }
        isFolderGone = gone
        fileTree?.showMessage(gone ? "This folder was deleted or moved to the Trash. Unsaved changes are kept." : nil)
        if !gone { reloadSidebar() }
    }

    private func checkFile(of tab: Tab, at path: String) {
        guard let known = stamps[tab.id] else {
            // Restored tabs are stamped on the first check, after launch.
            stamps[tab.id] = fileSystem.stamp(of: path)
            return
        }
        switch DiskCheck.change(of: path, known: known, in: fileSystem) {
        case .unchanged:
            break
        case .moved(let destination):
            tabs.setPath(destination, for: tab.id)
            documents[tab.id]?.fileDidMove(to: URL(fileURLWithPath: destination))
            deletedPaths.remove(path)
        case .deleted:
            deletedPaths.insert(path)
        case .modified(let stamp):
            stamps[tab.id] = stamp
            deletedPaths.remove(path)
            // Tabs not loaded yet read the file when shown.
            guard let document = documents[tab.id] else { return }
            if document.isDirty {
                conflicts.insert(tab.id)
            } else {
                try? document.reload()
            }
        }
    }

    /// The "Changed on disk" bar, when the active tab has a conflict.
    private func updateChangedBar() {
        guard let tab = tabs.active, conflicts.contains(tab.id), let document = documents[tab.id] else {
            barTabID = nil
            return workspaceView.showBar(nil)
        }
        guard barTabID != tab.id else { return }
        barTabID = tab.id
        let bar = ChangedOnDiskBar(fileName: document.title)
        bar.onReload = { [weak self] in
            guard let self else { return }
            do { try document.reload() } catch { presentError(error) }
            resolveConflict(tab.id)
        }
        bar.onKeepMine = { [weak self] in self?.resolveConflict(tab.id) }
        workspaceView.showBar(bar)
    }

    private func resolveConflict(_ id: UUID) {
        conflicts.remove(id)
        refresh()
        documents[id]?.engine.focus()
    }

    /// The tab showing `path`, also when it's opened through a symlink or with
    /// different letter case (F9).
    private func tab(showing path: String) -> Tab? {
        if let tab = tabs.tab(withPath: path) { return tab }
        guard let stamp = fileSystem.stamp(of: path) else { return nil }
        return tabs.tabs.first { stamps[$0.id]?.isSameFile(as: stamp) == true }
    }

    /// Tabs follow a renamed file, or files inside a renamed folder.
    func pathDidMove(from source: String, to destination: String) {
        for tab in tabs.tabs {
            guard let path = tab.path, let moved = PathMove.moved(path, from: source, to: destination) else { continue }
            tabs.setPath(moved, for: tab.id)
            documents[tab.id]?.fileDidMove(to: URL(fileURLWithPath: moved))
        }
        recentPaths = recentPaths.map { PathMove.moved($0, from: source, to: destination) ?? $0 }
        refresh()
    }

    /// Tabs of trashed files close, unless they have unsaved changes: those stay,
    /// marked "deleted", and saving recreates the file (F26, F23).
    func pathWasTrashed(_ trashed: String) {
        for tab in tabs.tabs {
            guard let path = tab.path, PathMove.moved(path, from: trashed, to: trashed) != nil else { continue }
            if hasUnsaved(tab) {
                deletedPaths.insert(path)
            } else {
                tabs.close(tab.id)
                documents[tab.id] = nil
                unsupported[tab.id] = nil
                pendingStates[tab.id] = nil
            }
        }
        // Unlike Cmd+W on the last tab, this never closes the window.
        showActive()
    }

    /// Selects `characters` on `line` of the active file (past the end: the last line).
    private func reveal(line: Int, characters: Range<Int> = 0..<0) {
        guard let engine = tabs.active.flatMap({ documents[$0.id] })?.engine else { return }
        let text = engine.text
        let line = min(line, TextPosition.lineCount(in: text))
        if let range = TextPosition.range(line: line, characters: characters, in: text) { engine.reveal(range) }
    }

    /// Cmd+Shift+F (F28): opens the search panel, starting with the selected text.
    @objc func findInFolder(_ sender: Any?) {
        guard let folderIndex else { return }
        let search = folderSearch ?? makeFolderSearch(in: folderIndex)
        workspaceView.showRightPanel(search.view)
        let selected = tabs.active.flatMap { documents[$0.id] }?.engine.selectedText ?? ""
        search.view.focus(prefill: selected.contains("\n") ? nil : selected)
    }

    private func makeFolderSearch(in index: FolderIndex) -> FolderSearch {
        let search = FolderSearch(searcher: searcher, folder: index.folder)
        search.includeIgnored = config.includeIgnoredFiles
        // Only files the search covers: the folder index skips gitignored ones like rg does.
        search.unsavedFiles = { [weak self, index] in
            guard let self else { return [:] }
            let searchable = Set(index.files)
            var unsaved: [String: String] = [:]
            for tab in tabs.tabs {
                guard let document = documents[tab.id], document.isDirty, let path = tab.path,
                      let relative = index.relativePath(of: path), searchable.contains(relative) else { continue }
                unsaved[relative] = document.engine.text
            }
            return unsaved
        }
        search.view.onOpenMatch = { [weak self] path, match in
            guard let self else { return }
            do {
                try open(path: index.absolutePath(of: path), preview: true)
            } catch {
                presentError(error)
                return
            }
            reveal(line: match.line, characters: match.ranges.first ?? 0..<0)
        }
        search.view.onClose = { [weak self] in
            guard let self else { return }
            workspaceView.showRightPanel(nil)
            if let tab = tabs.active { documents[tab.id]?.engine.focus() }
        }
        folderSearch = search
        return search
    }

    /// Cmd+B (F25), folder windows only.
    @objc func toggleFolderSidebar(_ sender: Any?) {
        guard fileTree != nil else { return }
        sidebarState.isVisible.toggle()
        workspaceView.showSidebar(width: sidebarState.isVisible ? sidebarState.width : nil)
        reloadSidebar()
        delegate?.workspaceDidChange(self)
    }

    /// Cmd+Shift+E, like VS Code: shows the sidebar if it's hidden and moves the keyboard to it.
    @objc func focusSidebar(_ sender: Any?) {
        guard let fileTree else { return }
        if !sidebarState.isVisible { toggleFolderSidebar(sender) }
        fileTree.focus()
    }

    /// Cmd+E: moves the keyboard to the active tab's editor.
    @objc func focusEditor(_ sender: Any?) {
        guard let tab = tabs.active else { return }
        if let view = unsupported[tab.id] { window?.makeFirstResponder(view) } else { documents[tab.id]?.engine.focus() }
    }

    // MARK: Active file actions

    /// These act on the sidebar's selected file or folder while the sidebar has the keyboard,
    /// and on the active tab's file otherwise, like VS Code. Returns false when the sidebar isn't focused.
    private func performOnFileTreeSelection(_ action: (String) -> FileTreeView.FileAction) -> Bool {
        guard let path = fileTree?.focusedPath, let folderIndex else { return false }
        perform(action(path), in: folderIndex)
        return true
    }

    /// Opt+Cmd+R, like VS Code.
    @objc func revealActiveFileInFinder(_ sender: Any?) {
        if performOnFileTreeSelection(FileTreeView.FileAction.revealInFinder) { return }
        tabs.active?.path.map(fileActions.revealInFinder)
    }

    /// Opt+Cmd+C, like VS Code.
    @objc func copyActivePath(_ sender: Any?) {
        if performOnFileTreeSelection(FileTreeView.FileAction.copyPath) { return }
        tabs.active?.path.map(fileActions.copyToClipboard)
    }

    /// Opt+Shift+Cmd+C, like VS Code: relative to the folder, or the full path outside it.
    @objc func copyActiveRelativePath(_ sender: Any?) {
        if performOnFileTreeSelection(FileTreeView.FileAction.copyRelativePath) { return }
        guard let path = tabs.active?.path else { return }
        fileActions.copyToClipboard(folder.flatMap { DisplayPath.relative(path, to: $0) } ?? path)
    }

    /// F2, like VS Code's rename in the explorer.
    @objc func renameActiveFile(_ sender: Any?) {
        if performOnFileTreeSelection(FileTreeView.FileAction.rename) { return }
        guard let path = tabs.active?.path, let window else { return }
        rename(path, window: window)
    }

    /// No shortcut: Cmd+Delete deletes to the line start in the editor (it trashes in the sidebar).
    @objc func trashActiveFile(_ sender: Any?) {
        if performOnFileTreeSelection(FileTreeView.FileAction.trash) { return }
        guard let path = tabs.active?.path, let window else { return }
        trash(path, window: window)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(findInFolder(_:)) { return folderIndex != nil }
        if [#selector(revealActiveFileInFinder(_:)), #selector(copyActivePath(_:)), #selector(copyActiveRelativePath(_:)),
            #selector(renameActiveFile(_:)), #selector(trashActiveFile(_:))]
            .contains(menuItem.action) {
            return fileTree?.focusedPath != nil || tabs.active?.path != nil
        }
        if menuItem.action == #selector(focusSidebar(_:)) { return fileTree != nil }
        if menuItem.action == #selector(newFileInFolder(_:)) { return folderIndex != nil }
        if menuItem.action == #selector(toggleFolderSidebar(_:)) {
            menuItem.title = sidebarState.isVisible && fileTree != nil ? "Hide Sidebar" : "Show Sidebar"
            return fileTree != nil
        }
        return true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var isDirty: Bool { tabs.tabs.contains(where: hasUnsaved) }

    /// Unsaved untitled text exists nowhere else, so this window is kept when Flyder opens other paths.
    var hasUnsavedUntitledText: Bool { tabs.tabs.contains { $0.path == nil && hasUnsaved($0) } }

    private func hasUnsaved(_ tab: Tab) -> Bool {
        if let document = documents[tab.id] { return document.isDirty }
        return pendingStates[tab.id]?.unsaved != nil || tab.path.map { unsavedFiles.byPath[$0] != nil } == true
    }

    /// The window's session. Unsaved text that changed since its last backup is added to `backups`,
    /// and files' unsaved text goes to `unsavedFiles`.
    func session(backups: inout [UUID: String]) -> WindowSession {
        var states = pendingStates
        for (id, document) in documents {
            var state = document.session(backups: &backups)
            if let path = document.url?.path {
                unsavedFiles.byPath[path] = state.unsaved
                state.unsaved = nil
            }
            states[id] = state
        }
        let frame = window?.frame ?? .zero
        return WindowSession(
            id: id,
            folder: folder,
            frame: [frame.origin.x, frame.origin.y, frame.width, frame.height],
            tabs: tabs,
            tabStates: states.filter { id, _ in tabs.tabs.contains { $0.id == id } },
            sidebar: folder == nil ? nil : sidebarState,
            recentPaths: recentPaths
        )
    }

    // MARK: Opening

    /// Opens `path` as a tab (or focuses its tab). Throws if the file can't be read.
    func open(path: String, preview: Bool = false) throws {
        if let existing = tab(showing: path), let existingPath = existing.path {
            tabs.open(path: existingPath, preview: preview)
        } else {
            // Stamped before reading, so a change made meanwhile is caught by the next check.
            let stamp = fileSystem.stamp(of: path)
            let document: Document?
            let kept = unsavedFiles.byPath[path]
            do {
                document = try Document(
                    contentsOf: URL(fileURLWithPath: path), unsaved: kept.flatMap(unsavedText), backup: kept?.backup, editor: config.editor
                )
            } catch is TextFileError {
                document = nil  // Not text: the tab says "No preview available".
            }
            let tab = tabs.open(path: path, preview: preview)
            if let document {
                add(document, for: tab.id)
                stamps[tab.id] = stamp
            } else {
                unsupported[tab.id] = UnsupportedFileView(path: path)
            }
            if preview {
                let replaced = Set(documents.keys).union(unsupported.keys).filter { id in !tabs.tabs.contains { $0.id == id } }
                for id in replaced {
                    documents[id] = nil
                    unsupported[id] = nil
                    stamps[id] = nil
                    conflicts.remove(id)
                }
            }
        }
        delegate?.workspace(self, didOpen: path)
        showActive()
    }

    func newUntitledTab() {
        let tab = tabs.openUntitled()
        add(Document(url: nil, file: TextFile(), editor: config.editor), for: tab.id)
        showActive()
    }

    func activate(_ id: UUID) {
        tabs.activate(id)
        showActive()
    }

    func contains(path: String) -> Bool { tab(showing: path) != nil }

    // MARK: Showing

    private func showActive() {
        guard let tab = tabs.active else {
            workspaceView.showEditor(nil)
            refresh()
            return
        }
        if let view = unsupported[tab.id] {
            workspaceView.showEditor(view)
            window?.makeFirstResponder(view)
            refresh()
            return
        }
        guard let document = document(for: tab) else {
            // A restored tab of a file that isn't text.
            if let path = tab.path, UnsupportedFileView.isUnsupported(path) {
                unsupported[tab.id] = UnsupportedFileView(path: path)
                return showActive()
            }
            // The file is gone and there was nothing unsaved: drop the tab.
            tabs.close(tab.id)
            showActive()
            return
        }
        workspaceView.showEditor(document.engine.view)
        if let path = tab.path {
            recentPaths.removeAll { $0 == path }
            recentPaths.insert(path, at: 0)
            if recentPaths.count > 30 { recentPaths.removeLast() }
        }
        document.engine.focus()
        refresh()
    }

    /// The tab's document, loading it now if it was restored lazily.
    private func document(for tab: Tab) -> Document? {
        if let document = documents[tab.id] { return document }
        let state = pendingStates.removeValue(forKey: tab.id)
        // Unsaved text is read from its backup only now, when the tab is first shown.
        let kept = state?.unsaved ?? tab.path.flatMap { unsavedFiles.byPath[$0] }
        let backup = kept?.backup
        let unsaved = kept.flatMap(unsavedText)
        let document: Document
        if let path = tab.path {
            let url = URL(fileURLWithPath: path)
            stamps[tab.id] = fileSystem.stamp(of: path)
            if let loaded = try? Document(contentsOf: url, unsaved: unsaved, backup: backup, editor: config.editor) {
                document = loaded
            } else if let unsaved {
                document = Document(url: url, file: unsaved, unsaved: unsaved, backup: backup, editor: config.editor)
            } else {
                return nil
            }
        } else {
            document = Document(url: nil, file: TextFile(), unsaved: unsaved, backup: backup, editor: config.editor)
        }
        add(document, for: tab.id)
        if let state {
            workspaceView.showEditor(document.engine.view)
            document.engine.selection = state.selection
            document.engine.scrollY = state.scrollY
        }
        return document
    }

    private func unsavedText(_ unsaved: UnsavedText) -> TextFile? {
        store.readBackup(unsaved.backup).map(unsaved.file)
    }

    private func add(_ document: Document, for id: UUID) {
        documents[id] = document
        document.onChange = { [weak self, weak document] in
            guard let self, let document else { return }
            if document.isDirty, tabs.tabs.first(where: { $0.id == id })?.isPreview == true {
                tabs.promote(id)
            }
            refresh()
        }
        document.engine.onSelectionChange = { [weak self] in
            if self?.tabs.activeID == id { self?.updateStatusBar() }
        }
    }

    private func updateStatusBar() {
        let document = tabs.activeID.flatMap { documents[$0] }
        workspaceView.statusBar.update(
            position: document?.engine.cursor.description, isDirty: document?.isDirty ?? false,
            note: document?.isTooLargeToHighlight == true ? "Highlighting off (large file)" : nil
        )
    }

    private func refresh() {
        let hints = TabNames.hints(for: tabs.tabs.map(\.path))
        workspaceView.tabBar.update(zip(tabs.tabs, hints).map { tab, hint in
            let document = documents[tab.id]
            let name = document?.title ?? tab.path.map { ($0 as NSString).lastPathComponent } ?? "Untitled"
            return TabBarView.Item(
                id: tab.id,
                title: name,
                hint: hint,
                toolTip: tab.path.map { DisplayPath.string(for: $0, folder: nil) },
                isPreview: tab.isPreview,
                isDeleted: tab.path.map(deletedPaths.contains) == true,
                isDirty: hasUnsaved(tab),
                isActive: tab.id == tabs.activeID
            )
        })
        // The active file relative to the folder (full path when outside it), then the folder.
        let activeName = tabs.active.map { tab in
            tab.path.map { DisplayPath.string(for: $0, folder: folder) } ?? documents[tab.id]?.title ?? "Untitled"
        }
        let title = [activeName, folder.map { ($0 as NSString).lastPathComponent }]
            .compactMap { $0 }.joined(separator: " - ")
        window?.title = title
        workspaceView.titleBar.title = title
        window?.isDocumentEdited = isDirty
        fileTree?.reveal(tabs.active?.path.flatMap { folderIndex?.relativePath(of: $0) })
        updateChangedBar()
        updateStatusBar()
        delegate?.workspaceDidChange(self)
    }

    private func promote(_ id: UUID) {
        tabs.promote(id)
        refresh()
    }

    // MARK: Tab actions

    /// Cmd+P (F27): picks a file and opens it as a regular (kept) tab. Typing ">" switches to commands.
    @objc func goToFile(_ sender: Any?) { showPalette(.files) }

    /// Cmd+Shift+P (F31): the palette in command mode.
    @objc func showCommandPalette(_ sender: Any?) { showPalette(.commands) }

    private func showPalette(_ mode: Palette.Mode) {
        palette.show(
            mode,
            over: workspaceView,
            index: folderIndex,
            openPaths: tabs.tabs.compactMap(\.path),
            // The current file isn't the one you're looking for: the one before it comes first.
            recentPaths: recentPaths.filter { $0 != tabs.active?.path },
            open: { [weak self] path, line in
                guard let self else { return }
                do { try open(path: path) } catch { presentError(error); return }
                if let line { reveal(line: line) }
            },
            goToLine: { [weak self] line in self?.reveal(line: line) },
            didClose: { [weak self] in
                guard let self, let tab = tabs.active else { return }
                documents[tab.id]?.engine.focus()
            }
        )
    }

    private func applyAppearance() {
        workspaceView.apply(config.appearance)
        // In these layouts the sidebar has no card or line below it.
        fileTree?.bottomFadeHeight = [.editorCard, .glow].contains(config.appearance.layout) ? 24 : 5
    }

    /// Cmd+Option+N, like VS Code's "New File...": picks a folder (the active file's, the last
    /// one used, the root, then any), then asks for the name.
    @objc func newFileInFolder(_ sender: Any?) {
        guard let folderIndex else { return }
        let activeFile = tabs.active?.path.flatMap { folderIndex.relativePath(of: $0) }
        let targets = NewFileTargets.targets(files: folderIndex.files, activeFile: activeFile, lastUsed: lastNewFileFolder)
        let rows = targets.map { target in
            let detail = switch target.kind {
            case .activeFileFolder: "current file's folder"
            case .lastUsed: "last used"
            case .root: "root folder"
            case .folder: ""
            }
            // "/" is the root, so it can't be mistaken for a folder with the root's name.
            return PaletteView.Row(title: "/" + target.folder, detail: detail) { [weak self] in
                self?.createFile(in: target.folder, index: folderIndex)
            }
        }
        palette.choose(
            rows, searchable: rows.filter { $0.detail.isEmpty }, placeholder: "New file in folder...", over: workspaceView,
            didClose: { [weak self] in self?.focusEditor(nil) }
        )
    }

    private func createFile(in folder: String, index: FolderIndex) {
        guard let window else { return }
        lastNewFileFolder = folder
        fileActions.newFile(in: folder.isEmpty ? index.folder : index.absolutePath(of: folder), window: window) { [weak self] path in
            guard let self else { return }
            reloadSidebar()
            do { try open(path: path) } catch { presentError(error) }
        }
    }

    @objc func selectNextTab(_ sender: Any?) { tabs.activate(offset: 1); showActive() }
    @objc func selectPreviousTab(_ sender: Any?) { tabs.activate(offset: -1); showActive() }
    /// Cmd+1...9: the menu item's tag is the number.
    @objc func selectTabByNumber(_ sender: NSMenuItem) { tabs.activate(number: sender.tag); showActive() }
    @objc func moveTabLeft(_ sender: Any?) { tabs.moveActive(.left); refresh() }
    @objc func moveTabRight(_ sender: Any?) { tabs.moveActive(.right); refresh() }
    @objc func moveTabToFirst(_ sender: Any?) { tabs.moveActive(.first); refresh() }
    @objc func moveTabToLast(_ sender: Any?) { tabs.moveActive(.last); refresh() }

    @objc func reopenClosedTab(_ sender: Any?) {
        guard tabs.reopenClosed() != nil else { return NSSound.beep() }
        showActive()
    }

    /// Cmd+W, like VS Code: closing the last tab leaves the window open and empty;
    /// Cmd+W in an empty window closes the window.
    @objc func closeTab(_ sender: Any?) {
        if let id = tabs.activeID { closeTab(id) } else { window?.performClose(nil) }
    }

    func closeTab(_ id: UUID) {
        // A tab restored lazily with unsaved text loads first, so closing it asks to save.
        if documents[id] == nil, let tab = tabs.tabs.first(where: { $0.id == id }), hasUnsaved(tab) { _ = document(for: tab) }
        guard let document = documents[id], document.isDirty, let window else { return removeTab(id) }
        activate(id)
        confirmSave(of: [document], in: window) { [weak self] in self?.removeTab(id) }
    }

    private func removeTab(_ id: UUID) {
        // Closed with "Don't Save" (or saved): opening the file again shows it as on disk.
        if let path = tabs.tabs.first(where: { $0.id == id })?.path { unsavedFiles.byPath[path] = nil }
        tabs.close(id)
        documents[id] = nil
        unsupported[id] = nil
        pendingStates[id] = nil
        stamps[id] = nil
        conflicts.remove(id)
        showActive()
    }

    // MARK: Saving

    @objc func saveDocument(_ sender: Any?) {
        guard let id = tabs.activeID, let document = documents[id] else { return }
        save(document, id: id, completion: nil)
    }

    @objc func saveDocumentAs(_ sender: Any?) {
        guard let id = tabs.activeID, let document = documents[id] else { return }
        chooseLocation(for: document, id: id, completion: nil)
    }

    private func save(_ document: Document, id: UUID, completion: ((Bool) -> Void)?) {
        guard document.url != nil else { return chooseLocation(for: document, id: id, completion: completion) }
        do {
            try document.save()
            if let path = document.url?.path {
                deletedPaths.remove(path)
                stamps[id] = fileSystem.stamp(of: path)
            }
            conflicts.remove(id)
            tabs.promote(id)
            refresh()
            completion?(true)
        } catch {
            saveFailed(document, id: id, error: error, completion: completion)
        }
    }

    /// Explains a failed save. When the file's folder is gone, offers Save As.
    private func saveFailed(_ document: Document, id: UUID, error: Error, completion: ((Bool) -> Void)?) {
        guard let window, let folder = document.url?.deletingLastPathComponent().path,
              !FileManager.default.fileExists(atPath: folder) else {
            presentError(error)
            completion?(false)
            return
        }
        let alert = NSAlert()
        alert.messageText = "Can't save \"\(document.title)\""
        alert.informativeText = "Its folder no longer exists. It may have been renamed, moved or deleted outside Flyder. Your changes are kept."
        alert.addButton(withTitle: "Save As...")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return completion?(false) ?? () }
            self?.chooseLocation(for: document, id: id, completion: completion)
        }
    }

    private func chooseLocation(for document: Document, id: UUID, completion: ((Bool) -> Void)?) {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = document.url?.lastPathComponent ?? "Untitled.md"
        if let folder { panel.directoryURL = URL(fileURLWithPath: folder) }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else {
                completion?(false)
                return
            }
            do {
                try document.save(to: url)
                if let path = tabs.tabs.first(where: { $0.id == id })?.path {
                    deletedPaths.remove(path)
                    unsavedFiles.byPath[path] = nil
                }
                tabs.setPath(url.path, for: id)
                stamps[id] = fileSystem.stamp(of: url.path)
                conflicts.remove(id)
                reloadSidebar()
                delegate?.workspace(self, didOpen: url.path)
                refresh()
                completion?(true)
            } catch {
                presentError(error)
                completion?(false)
            }
        }
    }

    /// Asks Save / Don't Save / Cancel for unsaved documents, then runs `proceed`
    /// unless the user cancels or a save fails.
    private func confirmSave(of documents: [Document], in window: NSWindow, proceed: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = documents.count == 1
            ? "Save changes to \"\(documents[0].title)\"?"
            : "Save changes to \(documents.count) files?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn:
                saveAll(documents, then: proceed)
            case .alertThirdButtonReturn:
                proceed()
            default:
                break
            }
        }
    }

    private func saveAll(_ remaining: [Document], then proceed: @escaping () -> Void) {
        guard let document = remaining.first else { return proceed() }
        guard let id = documents.first(where: { $0.value === document })?.key else { return }
        save(document, id: id) { [weak self] saved in
            if saved { self?.saveAll(Array(remaining.dropFirst()), then: proceed) }
        }
    }

    // MARK: Closing

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isCloseConfirmed { return true }
        if delegate?.workspaceShouldHideInsteadOfClosing(self) == true {
            delegate?.workspaceRequestsHide(self)
            return false
        }
        // Load lazily restored tabs with unsaved text so they can be saved.
        for tab in tabs.tabs where documents[tab.id] == nil && hasUnsaved(tab) { _ = document(for: tab) }
        let unsaved = tabs.tabs.compactMap { documents[$0.id] }.filter(\.isDirty)
        guard !unsaved.isEmpty else { return true }
        confirmSave(of: unsaved, in: sender) { [weak self] in
            guard let self else { return }
            // Saved or discarded: the files' unsaved text is no longer kept.
            for path in tabs.tabs.compactMap(\.path) { unsavedFiles.byPath[path] = nil }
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
        reloadSidebar()
    }
    func windowDidMove(_ notification: Notification) { delegate?.workspaceDidChange(self) }
}
