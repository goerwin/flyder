import AppKit
import FlyderCore

/// The settings (F32): the config file, read again whenever it changes, plus zoom and word
/// wrap from the View menu (F24). A bad config file keeps the last good settings.
@MainActor
final class SettingsController {
    private(set) var config = Config()
    /// Zoom and the wrap toggle (F24), kept in the session.
    var view = ViewState()
    /// The config file's settings with `view` applied: what the windows use.
    var windowConfig: Config {
        var config = config
        config.editor = view.applied(to: config.editor)
        return config
    }

    /// What the windows use changed. `zoomChanged`: the window zoom changed, which rebuilds them.
    var onChange: ((_ zoomChanged: Bool) -> Void)?
    var showError: ((ConfigError) -> Void)?
    /// The config file works again after an error: the error shown is out of date.
    var errorFixed: (() -> Void)?

    private var stamp: FileStamp?
    private let shortcuts = ShortcutOverrides()
    private let loginItem: LoginItem = AppLoginItem()
    /// A problem found at launch, shown once the windows are up.
    private var launchError: ConfigError?

    /// At launch, before any window: the font size and zoom shape the first frame.
    func load() {
        stamp = LocalFileSystem().stamp(of: ConfigFile.path)
        read(atLaunch: true)
    }

    /// Once the windows are up.
    func finishLaunching() {
        syncLoginItem()
        if let launchError { showError?(launchError) }
        launchError = nil
    }

    /// Reads the config file again if it changed.
    func reloadIfChanged() {
        let current = LocalFileSystem().stamp(of: ConfigFile.path)
        guard current != stamp else { return }
        stamp = current
        read(atLaunch: false)
    }

    private func read(atLaunch: Bool) {
        switch ConfigFile.load() {
        case .success(let loaded):
            if !atLaunch { errorFixed?() }
            guard atLaunch || loaded != config else { return }
            let zoomChanged = loaded.windowZoom != config.windowZoom
            let loginChanged = loaded.launchAtLogin != config.launchAtLogin
            config = loaded
            Zoom.factor = loaded.windowZoom
            Colors.appearance = loaded.appearance
            shortcuts.apply(loaded.shortcuts)
            if atLaunch { return }
            onChange?(zoomChanged)
            if loginChanged { syncLoginItem() }
        case .failure(let error):
            if atLaunch { launchError = error } else { showError?(error) }
        }
    }

    private func syncLoginItem() {
        guard loginItem.isEnabled != config.launchAtLogin else { return }
        do {
            try loginItem.setEnabled(config.launchAtLogin)
        } catch {
            showError?(ConfigError(message: "Couldn't \(config.launchAtLogin ? "turn on" : "turn off") launch at login: \(error.localizedDescription)"))
        }
    }

    // MARK: Zoom and wrap (F24)

    func zoom(by step: Double) { changeView { $0.zoom(by: step, base: config.editor.fontSize) } }
    func resetZoom() { changeView { $0.fontZoom = 0 } }

    var wraps: Bool { windowConfig.editor.wrap }

    func toggleWrap() {
        let wrap = !wraps
        changeView { $0.wrap = wrap }
    }

    private func changeView(_ change: (inout ViewState) -> Void) {
        change(&view)
        onChange?(false)
    }
}
