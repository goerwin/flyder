import AppKit
import Sparkle

/// Sparkle updates from the GitHub releases (F35). Sparkle's own scheduled checks would keep
/// a timer while Flyder is hidden (F4), so they're off (`SUEnableAutomaticChecks`) and Flyder
/// checks when it's shown instead, at most once a day.
@MainActor
final class Updates {
    private static let checkInterval: TimeInterval = 24 * 60 * 60
    private let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    private var isStarted = false

    var canCheck: Bool { controller.updater.canCheckForUpdates }

    /// Checks in the background when the last check is a day old. Builds from source
    /// (version 0.0.0) only check from the menu.
    func checkIfDue() {
        start()
        guard Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String != "0.0.0" else { return }
        if let last = controller.updater.lastUpdateCheckDate, Date().timeIntervalSince(last) < Self.checkInterval { return }
        controller.updater.checkForUpdatesInBackground()
    }

    func checkNow() {
        start()
        NSApp.activate()
        controller.checkForUpdates(nil)
    }

    private func start() {
        guard !isStarted else { return }
        isStarted = true
        controller.startUpdater()
    }
}
