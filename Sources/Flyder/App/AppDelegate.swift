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
    /// The saved session until launch decides which of its windows come back (F3).
    private var launchSession: Session?
    private let unsavedFiles = UnsavedFiles()
    private var saveWork: DispatchWorkItem?
    private var menuBarItem: MenuBarItem?
    private var messagePort: MessagePortServer?
    /// Hidden mode (F4): windows are ordered out but kept in memory, so showing them again is instant.
    private var isHidden = false
    /// Files and untitled windows opened during launch arrive before didFinishLaunching.
    private var isLaunched = false
    private let watcher: FileWatcher = FSEventsWatcher()
    // MARK: Settings (F32)
    private var config = Config()
    /// Zoom and the wrap toggle (F24), saved in the session.
    private var view = ViewState()
    /// The config file's settings with `view` applied: what the windows use.
    private var windowConfig: Config {
        var config = config
        config.editor = view.applied(to: config.editor)
        config.editor.fontSize *= config.windowZoom
        return config
    }
    private var configStamp: FileStamp?
    private let shortcuts = ShortcutOverrides()
    private let loginItem: LoginItem = AppLoginItem()
    /// A config error found at launch, shown once the window is up.
    private var launchConfigError: ConfigError?

    // MARK: Launch

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = MainMenu.make(delegate: self)
        // Before any window: the font size shapes the first frame.
        reloadConfig(showErrors: false)
        loadSession()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarItem = MenuBarItem(delegate: self)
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
            syncLoginItem()
            if let error = launchConfigError { showConfigError(error) }
            launchConfigError = nil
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
        var paths = paths
        var target: WorkspaceWindowController?
        if let first = paths.first, isFolder(first) {
            paths.removeFirst()
            target = window(forFolder: first)
        }
        for path in paths {
            if isFolder(path) {
                target = window(forFolder: path)
                continue
            }
            if let existing = windows.first(where: { $0.contains(path: path) }) {
                try? existing.open(path: path)
                target = existing
                continue
            }
            let candidates = windows.map { WindowRouter.Candidate(id: $0.id, folder: $0.folder) }
            let id = target?.id ?? WindowRouter.window(forFile: path, in: candidates, lastActive: lastActiveID)
            let workspace = windows.first { $0.id == id } ?? makeWindow(WindowSession())
            do {
                try workspace.open(path: path)
                target = workspace
            } catch {
                presentOpenError(error, path: path)
            }
        }
        if let target { focus(target) }
        if windows.isEmpty { newWindow(nil) }
    }

    private func window(forFolder folder: String) -> WorkspaceWindowController {
        recents.add(folder)
        let candidates = windows.map { WindowRouter.Candidate(id: $0.id, folder: $0.folder) }
        if let id = WindowRouter.window(forFolder: folder, in: candidates), let window = windows.first(where: { $0.id == id }) {
            return window
        }
        return makeWindow(WindowSession(folder: folder))
    }

    private func isFolder(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    // MARK: Actions

    @objc func newWindow(_ sender: Any?) {
        showAll(createIfEmpty: false)
        let workspace = makeWindow(WindowSession())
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
    }

    @objc func showFlyder(_ sender: Any?) { showAll() }

    /// Cmd+, (F32): the config file, opened as a tab.
    @objc func openSettings(_ sender: Any?) {
        do {
            try ConfigFile.create()
        } catch {
            return presentOpenError(error, path: ConfigFile.path)
        }
        open([ConfigFile.path])
        updateWatching()
    }

    @objc func quitCompletely(_ sender: Any?) { NSApp.terminate(sender) }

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

    private func makeWindow(_ session: WindowSession) -> WorkspaceWindowController {
        let workspace = WorkspaceWindowController(
            session: session, config: windowConfig, fileLister: fileLister, fileMatcher: fileMatcher,
            fileSystem: LocalFileSystem(), searcher: contentSearcher, store: store, unsavedFiles: unsavedFiles
        )
        workspace.delegate = self
        if session.frame == nil, let previous = activeWindow?.window, let window = workspace.window {
            window.setFrameTopLeftPoint(previous.cascadeTopLeft(from: NSPoint(x: previous.frame.minX, y: previous.frame.maxY)))
        }
        windows.append(workspace)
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
        }
        if windows.isEmpty {
            if createIfEmpty { newWindow(nil) }
            return
        }
        // The last active window ends up in front.
        for workspace in windows where workspace.id != lastActiveID { workspace.window?.orderFront(nil) }
        if let active = windows.first(where: { $0.id == lastActiveID }) ?? windows.last { focus(active) }
    }

    private func presentOpenError(_ error: Error, path: String) {
        let alert = NSAlert()
        alert.messageText = "Can't open \"\((path as NSString).lastPathComponent)\""
        switch error as? TextFileError {
        case .binary: alert.informativeText = "It looks like a binary file. Flyder only opens text files."
        case .notUTF8: alert.informativeText = "It isn't valid UTF-8 text."
        case nil: alert.informativeText = error.localizedDescription
        }
        alert.runModal()
    }

    // MARK: Changes on disk (F23)

    /// Checks every window and the config file against the disk, then watches them.
    private func catchUpWithDisk() {
        reloadConfig(showErrors: true)
        windows.forEach { $0.checkDisk() }
        updateWatching()
    }

    private func updateWatching() {
        guard isLaunched, !isHidden else { return }
        var paths = windows.reduce(into: Set<String>()) { $0.formUnion($1.watchedPaths) }
        let configFolder = (ConfigFile.path as NSString).deletingLastPathComponent
        if FileManager.default.fileExists(atPath: configFolder) { paths.insert(configFolder) }
        watcher.watch(paths) { [weak self] changed in
            self?.reloadConfig(showErrors: true)
            self?.windows.forEach { $0.diskDidChange(in: changed) }
        }
    }

    // MARK: Settings (F32)

    /// Reads the config file if it changed. A bad one keeps the last good settings.
    private func reloadConfig(showErrors: Bool) {
        let stamp = LocalFileSystem().stamp(of: ConfigFile.path)
        guard stamp != configStamp || !isLaunched && configStamp == nil else { return }
        configStamp = stamp
        switch ConfigFile.load() {
        case .success(let loaded):
            guard loaded != config || !isLaunched else { return }
            let loginChanged = loaded.launchAtLogin != config.launchAtLogin
            let zoomChanged = loaded.windowZoom != config.windowZoom
            config = loaded
            Zoom.factor = loaded.windowZoom
            shortcuts.apply(loaded.shortcuts)
            Colors.appearance = loaded.appearance
            windows.forEach { $0.config = windowConfig }
            if zoomChanged, isLaunched { reopenWindows() }
            if loginChanged, isLaunched { syncLoginItem() }
        case .failure(let error):
            if showErrors { showConfigError(error) } else { launchConfigError = error }
        }
    }

    private func syncLoginItem() {
        guard loginItem.isEnabled != config.launchAtLogin else { return }
        do {
            try loginItem.setEnabled(config.launchAtLogin)
        } catch {
            showConfigError(ConfigError(message: "Couldn't \(config.launchAtLogin ? "turn on" : "turn off") launch at login: \(error.localizedDescription)"))
        }
    }

    private func showConfigError(_ error: ConfigError) {
        let alert = NSAlert()
        alert.messageText = "Flyder couldn't use config.json"
        alert.informativeText = error.message + "\n\nThe last working settings stay in use."
        if let window = activeWindow?.window, window.isVisible {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    // MARK: Zoom and wrap (F24)

    @objc func zoomIn(_ sender: Any?) { changeView { $0.zoom(by: 1, base: config.editor.fontSize) } }
    @objc func zoomOut(_ sender: Any?) { changeView { $0.zoom(by: -1, base: config.editor.fontSize) } }
    @objc func resetZoom(_ sender: Any?) { changeView { $0.fontZoom = 0 } }
    @objc func toggleWordWrap(_ sender: Any?) {
        let wrap = !windowConfig.editor.wrap
        changeView { $0.wrap = wrap }
    }

    private func changeView(_ change: (inout ViewState) -> Void) {
        change(&view)
        windows.forEach { $0.config = windowConfig }
        scheduleSave()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleWordWrap(_:)) { menuItem.state = windowConfig.editor.wrap ? .on : .off }
        return true
    }

    // MARK: Session (F2, F3, F6)

    private func loadSession() {
        guard let session = store.load() else { return }
        recents = session.recents
        view = session.view ?? ViewState()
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
        let session = Session(windows: windows, recents: recents, view: view, unsavedFiles: unsavedFiles.byPath)
        sessionWriter.save(session, backups: backups, wait: wait)
    }

    // MARK: WorkspaceWindowDelegate

    func workspaceDidChange(_ workspace: WorkspaceWindowController) {
        scheduleSave()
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
        windows.forEach { $0.pathDidMove(from: source, to: destination) }
    }

    func workspace(_ workspace: WorkspaceWindowController, didTrash path: String) {
        windows.forEach { $0.pathWasTrashed(path) }
    }

    /// Dropped files open as tabs in that window (or focus their tab if already open elsewhere).
    /// A window has one root folder, so each dropped folder opens in its own window.
    func workspace(_ workspace: WorkspaceWindowController, didReceiveDrop paths: [String]) {
        var target = workspace
        for path in paths {
            if isFolder(path) {
                target = window(forFolder: path)
            } else if let existing = windows.first(where: { $0.contains(path: path) }) {
                try? existing.open(path: path)
                target = existing
            } else {
                do {
                    try workspace.open(path: path)
                    target = workspace
                } catch {
                    presentOpenError(error, path: path)
                }
            }
        }
        focus(target)
    }
}
