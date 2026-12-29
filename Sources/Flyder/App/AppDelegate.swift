import AppKit
import FlyderCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, WorkspaceWindowDelegate {
    private var windows: [WorkspaceWindowController] = []
    private var lastActiveID: UUID?
    private(set) var recents = RecentItems()
    private let store: SessionStore = {
        // `make bench` uses its own session so it never touches the real one.
        if let path = ProcessInfo.processInfo.environment["FLYDER_SESSION_PATH"] {
            return FileSessionStore(url: URL(fileURLWithPath: path))
        }
        return FileSessionStore.applicationSupport()
    }()
    private lazy var sessionWriter = SessionWriter(store: store)
    /// A week of versions of the files Flyder saves, next to a session given by the environment.
    private let history = HistoryWriter(store: {
        if let path = ProcessInfo.processInfo.environment["FLYDER_SESSION_PATH"] {
            return FileHistoryStore(root: URL(fileURLWithPath: path).deletingLastPathComponent().appending(path: "History"))
        }
        return FileHistoryStore.applicationSupport()
    }())
    /// The saved session until launch decides which of its windows come back (F3).
    private var launchSession: Session?
    private let unsavedFiles = UnsavedFiles()
    private var saveWork: DispatchWorkItem?
    private var menuBarItem: MenuBarItem?
    private var messagePort: MessagePortServer?
    /// Hidden mode (F4): windows are ordered out but kept in memory, so showing them again is instant.
    private var isHidden = false
    /// An empty window made just after hiding, so opening a file then doesn't wait for one.
    private var spareWindow: WorkspaceWindowController?
    /// Files and untitled windows opened during launch arrive before didFinishLaunching.
    private var isLaunched = false
    private let watcher: FileWatcher = FSEventsWatcher()
    private let fileSystem = LocalFileSystem()
    private let settings = SettingsController()
    private lazy var updates = Updates()

    // MARK: Launch

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = MainMenu.make(delegate: self)
        settings.onChange = { [weak self] zoomChanged in self?.settingsDidChange(zoomChanged: zoomChanged) }
        settings.showError = { [weak self] in self?.showConfigError($0) }
        settings.errorFixed = { [weak self] in self?.dismissConfigError() }
        // Before any window: the font size shapes the first frame.
        settings.load()
        loadSession()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarItem = MenuBarItem(delegate: self)
        history.pruneSoon()
        messagePort = MessagePortServer { [weak self] message in
            switch message {
            case .open(let paths):
                if paths.isEmpty { self?.showAll() } else { self?.open(paths) }
                LaunchBenchmark.markWindowReady()
            case .quit:
                NSApp.terminate(nil)
            }
        }
        restoreWindows(openingPaths: false)
        isLaunched = true
        LaunchBenchmark.markWindowReady()
        // Not needed for the first frame.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            catchUpWithDisk()
            settings.finishLaunching()
            updates.checkIfDue()
        }
    }

    /// Asked when Flyder launches without files or folders: the whole session comes back.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        restoreWindows(openingPaths: false)
        return windows.isEmpty
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        newWindow(nil)
        if isLaunched { LaunchBenchmark.markWindowReady() }
        return true
    }

    /// Clicking the app in Alfred/Spotlight/Finder while hidden shows the windows again.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showAll()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        restoreWindows(openingPaths: true)
        open(urls.map { $0.standardizedFileURL.path })
        if isLaunched { LaunchBenchmark.markWindowReady() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        saveSession(wait: true)
        history.flush()
        return .terminateNow
    }

    // MARK: Opening (F8, F9, F10)

    /// `[folder] [file ...]`: a leading folder gets (or reuses) its window and the files open in it.
    /// Files alone go to the window whose folder contains them, else the last active window.
    func open(_ paths: [String]) {
        // Like a fresh launch with paths: only these show, not the hidden session (F3).
        if isHidden {
            for workspace in windows where !workspace.hasUnsavedUntitledText { workspace.discard() }
        }
        showAll(createIfEmpty: false)
        let target = open(paths) { [self] path, target in
            let candidates = windows.map { WindowRouter.Candidate(id: $0.id, folder: $0.folder) }
            let id = target?.id ?? WindowRouter.window(forFile: path, in: candidates, lastActive: lastActiveID)
            return windows.first { $0.id == id } ?? makeWindow()
        }
        if let target { focus(target) }
        if windows.isEmpty { newWindow(nil) }
    }

    /// A folder gets (or reuses) its window. A file already open in a window is shown there;
    /// otherwise it opens in the window `place` picks, given the window used last. Returns
    /// the window used last.
    private func open(
        _ paths: [String], place: (_ file: String, _ last: WorkspaceWindowController?) -> WorkspaceWindowController
    ) -> WorkspaceWindowController? {
        var target: WorkspaceWindowController?
        for path in paths {
            if fileSystem.stamp(of: path)?.isFolder == true {
                target = window(forFolder: path)
            } else if let existing = windows.first(where: { $0.contains(path: path) }) {
                try? existing.open(path: path)
                target = existing
            } else {
                let workspace = place(path, target)
                do {
                    try workspace.open(path: path)
                    target = workspace
                } catch {
                    workspace.show(error)
                }
            }
        }
        return target
    }

    private func window(forFolder folder: String) -> WorkspaceWindowController {
        recents.add(folder)
        let candidates = windows.map { WindowRouter.Candidate(id: $0.id, folder: $0.folder) }
        if let id = WindowRouter.window(forFolder: folder, in: candidates), let window = windows.first(where: { $0.id == id }) {
            return window
        }
        return makeWindow(WindowSession(folder: folder))
    }

    // MARK: Actions

    @objc func newWindow(_ sender: Any?) {
        showAll(createIfEmpty: false)
        let workspace = makeWindow()
        workspace.newUntitledTab()
        focus(workspace)
    }

    @objc func newTab(_ sender: Any?) {
        guard let workspace = activeWindow else { return newWindow(sender) }
        workspace.newUntitledTab()
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK else { return }
        open(panel.urls.map(\.path))
    }

    @objc func openRecent(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        open([path])
    }

    /// Cmd+Q: hide everything and keep running (F4).
    @objc func hideFlyder(_ sender: Any?) {
        saveSession(wait: true)
        windows.forEach { $0.window?.orderOut(nil) }
        isHidden = true
        // Watching costs nothing while hidden; showing again catches up (F23).
        watcher.watch([]) { _ in }
        NSApp.setActivationPolicy(.accessory)
        // Once, when the windows are gone from the screen. Nothing else runs while hidden (F4).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self, isHidden, spareWindow == nil else { return }
            spareWindow = buildWindow(WindowSession())
            spareWindow?.window?.contentView?.layoutSubtreeIfNeeded()
        }
    }

    @objc func showFlyder(_ sender: Any?) { showAll() }

    /// Cmd+, (F32): the config file, opened as a tab.
    @objc func openSettings(_ sender: Any?) {
        do {
            try ConfigFile.create()
        } catch {
            if let activeWindow { activeWindow.show(error) } else { NSApp.presentError(error) }
            return
        }
        open([ConfigFile.path])
        updateWatching()
    }

    @objc func quitCompletely(_ sender: Any?) { NSApp.terminate(sender) }

    @objc func checkForUpdates(_ sender: Any?) { updates.checkNow() }

    // MARK: Windows

    // Search backends (F30): the one place that picks them. Alternatives behind the same
    // interfaces: `RipgrepFileLister`, `FzfMatcher` (`make bench` compares them).
    /// `rg` and `fd` ship inside the app bundle, next to the Flyder binary (see Scripts/build-app.sh).
    private let ripgrep = Bundle.main.executableURL!.deletingLastPathComponent().appending(path: "rg")
    private let fd = Bundle.main.executableURL!.deletingLastPathComponent().appending(path: "fd")
    private lazy var fileLister: FileLister = FdFileLister(executable: fd)
    private let fileMatcher: FileMatcher = FileFinder()
    private lazy var contentSearcher: ContentSearcher = RipgrepContentSearcher(executable: ripgrep)

    private var activeWindow: WorkspaceWindowController? {
        windows.first { $0.window?.isKeyWindow == true } ?? windows.first { $0.id == lastActiveID } ?? windows.last
    }

    private func buildWindow(_ session: WindowSession) -> WorkspaceWindowController {
        WorkspaceWindowController(
            session: session, config: settings.windowConfig, fileLister: fileLister, fileMatcher: fileMatcher,
            fileSystem: fileSystem, searcher: contentSearcher, store: store, unsavedFiles: unsavedFiles, history: history
        )
    }

    /// Without a session, an empty window: the spare one if it's there.
    private func makeWindow(_ session: WindowSession? = nil) -> WorkspaceWindowController {
        let workspace = session.map(buildWindow) ?? spareWindow ?? buildWindow(WindowSession())
        if workspace === spareWindow { spareWindow = nil }
        workspace.delegate = self
        if session?.frame == nil, let window = workspace.window {
            // The screen may have changed since a spare window was made.
            WorkspaceWindowController.placeOnScreen(window)
            if let previous = activeWindow?.window {
                window.setFrameTopLeftPoint(previous.cascadeTopLeft(from: NSPoint(x: previous.frame.minX, y: previous.frame.maxY)))
            }
        }
        windows.append(workspace)
        // Its first paths were found before it had a delegate.
        updateWatching()
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidBecomeKey(_:)),
            name: NSWindow.didBecomeKeyNotification, object: workspace.window
        )
        return workspace
    }

    @objc private func windowDidBecomeKey(_ notification: Notification) {
        lastActiveID = windows.first { $0.window === notification.object as? NSWindow }?.id
    }

    private func focus(_ workspace: WorkspaceWindowController) {
        workspace.window?.makeKeyAndOrderFront(nil)
        lastActiveID = workspace.id
        // Deprecated, but plain activate() is ignored when the request comes from the
        // `flyder` CLI's message port instead of LaunchServices (checked on macOS 27).
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showAll(createIfEmpty: Bool = true) {
        guard isHidden || windows.isEmpty else { return }
        if isHidden {
            isHidden = false
            NSApp.setActivationPolicy(.regular)
            catchUpWithDisk()
            updates.checkIfDue()
        }
        if windows.isEmpty {
            if createIfEmpty { newWindow(nil) }
            return
        }
        // The last active window ends up in front.
        for workspace in windows where workspace.id != lastActiveID { workspace.window?.orderFront(nil) }
        if let active = windows.first(where: { $0.id == lastActiveID }) ?? windows.last { focus(active) }
    }

    // MARK: Changes on disk (F23)

    /// Checks every window and the config file against the disk, then watches them.
    private func catchUpWithDisk() {
        settings.reloadIfChanged()
        windows.forEach { $0.checkDisk() }
        updateWatching()
    }

    private func updateWatching() {
        guard isLaunched, !isHidden else { return }
        var paths = windows.reduce(into: Set<String>()) { $0.formUnion($1.watchedPaths) }
        let configFolder = (ConfigFile.path as NSString).deletingLastPathComponent
        if FileManager.default.fileExists(atPath: configFolder) { paths.insert(configFolder) }
        watcher.watch(paths) { [weak self] changed in
            self?.settings.reloadIfChanged()
            self?.windows.forEach { $0.diskDidChange(in: changed) }
        }
    }

    // MARK: Settings (F32)

    private func settingsDidChange(zoomChanged: Bool) {
        windows.forEach { $0.config = settings.windowConfig }
        spareWindow = nil  // made with the old settings
        if zoomChanged { reopenWindows() }
        // Zoom and wrap are kept in the session.
        scheduleSave()
    }

    /// The config error on screen, if any: a newer error replaces it, and fixing the file closes it.
    private var configErrorAlert: NSAlert?

    private func showConfigError(_ error: ConfigError) {
        dismissConfigError()
        let alert = NSAlert()
        alert.messageText = "Flyder couldn't use config.json"
        alert.informativeText = error.message + "\n\nThe last working settings stay in use."
        configErrorAlert = alert
        if let window = activeWindow?.window, window.isVisible {
            alert.beginSheetModal(for: window) { [weak self, weak alert] _ in
                if self?.configErrorAlert === alert { self?.configErrorAlert = nil }
            }
        } else {
            alert.runModal()
            configErrorAlert = nil
        }
    }

    private func dismissConfigError() {
        guard let alert = configErrorAlert else { return }
        configErrorAlert = nil
        alert.window.sheetParent?.endSheet(alert.window)
    }

    // MARK: Zoom and wrap (F24)

    @objc func zoomIn(_ sender: Any?) { settings.zoom(by: 1) }
    @objc func zoomOut(_ sender: Any?) { settings.zoom(by: -1) }
    @objc func resetZoom(_ sender: Any?) { settings.resetZoom() }
    @objc func zoomWindowIn(_ sender: Any?) { settings.zoomWindow(by: 0.1) }
    @objc func zoomWindowOut(_ sender: Any?) { settings.zoomWindow(by: -0.1) }
    @objc func resetWindowZoom(_ sender: Any?) { settings.resetWindowZoom() }
    @objc func toggleWordWrap(_ sender: Any?) { settings.toggleWrap() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleWordWrap(_:)) { menuItem.state = settings.wraps ? .on : .off }
        if menuItem.action == #selector(checkForUpdates(_:)) { return updates.canCheck }
        return true
    }

    // MARK: Session (F2, F3, F6)

    private func loadSession() {
        guard let session = store.load() else { return }
        recents = session.recents
        settings.view = session.view
        unsavedFiles.byPath = session.unsavedFiles
        launchSession = session
    }

    /// Brings back the saved windows, once, at launch. With paths, only the ones holding
    /// unsaved untitled text. Files' unsaved text comes back whenever the file is opened.
    private func restoreWindows(openingPaths: Bool) {
        guard let session = launchSession else { return }
        launchSession = nil
        for windowSession in session.windowsToRestore(openingPaths: openingPaths) {
            let workspace = makeWindow(windowSession)
            workspace.window?.orderFront(nil)
            lastActiveID = workspace.id
        }
    }

    /// UI sizes are read when views are built (`Zoom`), so a new window zoom rebuilds the
    /// windows from the session, like a relaunch. Undo history starts over.
    private func reopenWindows() {
        saveSession(wait: true)
        guard let session = store.load() else { return }
        let active = lastActiveID
        windows.forEach { $0.discard() }
        for windowSession in session.windowsToRestore(openingPaths: false) {
            let workspace = makeWindow(windowSession)
            if !isHidden { workspace.window?.orderFront(nil) }
        }
        if !isHidden, let workspace = windows.first(where: { $0.id == active }) ?? windows.last { focus(workspace) }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveSession(wait: false) }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// Builds the session on the main thread (cheap: only text changed since the last backup is
    /// copied) and writes it in the background. `wait` when quitting or hiding.
    private func saveSession(wait: Bool) {
        saveWork?.cancel()
        saveWork = nil
        // The last active window is restored last, so it ends up in front.
        let ordered = windows.filter { $0.id != lastActiveID } + windows.filter { $0.id == lastActiveID }
        var backups: [UUID: String] = [:]
        let windows = ordered.map { $0.session(backups: &backups) }
        let session = Session(windows: windows, recents: recents, view: settings.view, unsavedFiles: unsavedFiles.byPath)
        sessionWriter.save(session, backups: backups, wait: wait)
    }

    // MARK: WorkspaceWindowDelegate

    func workspaceDidChange(_ workspace: WorkspaceWindowController) {
        scheduleSave()
    }

    func workspaceDidChangeWatchedPaths(_ workspace: WorkspaceWindowController) {
        updateWatching()
    }

    func workspaceShouldHideInsteadOfClosing(_ workspace: WorkspaceWindowController) -> Bool {
        windows.filter { $0.window?.isVisible == true }.count <= 1
    }

    func workspaceRequestsHide(_ workspace: WorkspaceWindowController) { hideFlyder(nil) }

    func workspaceDidClose(_ workspace: WorkspaceWindowController) {
        windows.removeAll { $0 === workspace }
        updateWatching()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: workspace.window)
        scheduleSave()
    }

    func workspace(_ workspace: WorkspaceWindowController, didOpen path: String) {
        recents.add(path)
    }

    func workspace(_ workspace: WorkspaceWindowController, didMove source: String, to destination: String) {
        unsavedFiles.pathDidMove(from: source, to: destination)
        history.moved(source, to: destination)
        windows.forEach { $0.pathDidMove(from: source, to: destination) }
    }

    func workspace(_ workspace: WorkspaceWindowController, didTrash path: String) {
        windows.forEach { $0.pathWasTrashed(path) }
    }

    /// Dropped files open as tabs in that window (or focus their tab if already open elsewhere).
    /// A window has one root folder, so each dropped folder opens in its own window.
    func workspace(_ workspace: WorkspaceWindowController, didReceiveDrop paths: [String]) {
        focus(open(paths) { _, _ in workspace } ?? workspace)
    }
}
