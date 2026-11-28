import AppKit
import FlyderCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windows: [EditorWindowController] = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = MainMenu.make()
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { true }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        newWindow(nil)
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.hasDirectoryPath {
                NSSound.beep() // Folders arrive in M3.
            } else {
                open(url)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // Temporary until hot exit (M2): quitting with unsaved changes asks first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard windows.contains(where: \.isDirty) else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Quit with unsaved changes?"
        alert.informativeText = "Unsaved changes will be lost."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit").hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    // MARK: Actions

    @objc func newWindow(_ sender: Any?) {
        show(EditorWindowController(fileURL: nil, file: TextFile()))
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        panel.urls.forEach(open)
    }

    // MARK: Windows

    private func open(_ url: URL) {
        let url = url.standardizedFileURL
        if let existing = windows.first(where: { $0.fileURL?.standardizedFileURL == url }) {
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        do {
            show(try EditorWindowController(contentsOf: url))
        } catch {
            presentOpenError(error, url: url)
        }
    }

    private func show(_ controller: EditorWindowController) {
        let previous = windows.last?.window
        windows.append(controller)
        controller.onClose = { [weak self] closed in
            self?.windows.removeAll { $0 === closed }
        }
        controller.show(cascadingFrom: previous)
    }

    private func presentOpenError(_ error: Error, url: URL) {
        let alert = NSAlert()
        alert.messageText = "Can't open \"\(url.lastPathComponent)\""
        switch error as? TextFileError {
        case .binary: alert.informativeText = "It looks like a binary file. Flyder only opens text files."
        case .notUTF8: alert.informativeText = "It isn't valid UTF-8 text."
        case nil: alert.informativeText = error.localizedDescription
        }
        alert.runModal()
    }
}
