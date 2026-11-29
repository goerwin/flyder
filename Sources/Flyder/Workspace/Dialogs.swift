import AppKit

/// The questions a window asks while saving and closing, as a port so tests can answer them.
@MainActor
protocol Dialogs {
    /// Save / Don't Save / Cancel, for unsaved files about to close.
    func confirmSave(of titles: [String]) async -> SaveChoice
    /// The file's folder no longer exists. True: the user chose Save As.
    func offerSaveAs(title: String) async -> Bool
    /// Where to save, starting from `name` in `directory`. Nil: cancelled.
    func saveLocation(name: String, directory: String?) async -> URL?
    func show(_ error: Error)
}

enum SaveChoice {
    case save, dontSave, cancel
}

/// `Dialogs` as sheets on a window.
@MainActor
struct SheetDialogs: Dialogs {
    let window: () -> NSWindow?

    func confirmSave(of titles: [String]) async -> SaveChoice {
        guard let window = window() else { return .cancel }
        let alert = NSAlert()
        alert.messageText = titles.count == 1 ? "Save changes to \"\(titles[0])\"?" : "Save changes to \(titles.count) files?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save").hasDestructiveAction = true
        switch await alert.beginSheetModal(for: window) {
        case .alertFirstButtonReturn: return .save
        case .alertThirdButtonReturn: return .dontSave
        default: return .cancel
        }
    }

    func offerSaveAs(title: String) async -> Bool {
        guard let window = window() else { return false }
        let alert = NSAlert()
        alert.messageText = "Can't save \"\(title)\""
        alert.informativeText = "Its folder no longer exists. It may have been renamed, moved or deleted outside Flyder. Your changes are kept."
        alert.addButton(withTitle: "Save As...")
        alert.addButton(withTitle: "Cancel")
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    func saveLocation(name: String, directory: String?) async -> URL? {
        guard let window = window() else { return nil }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        if let directory { panel.directoryURL = URL(fileURLWithPath: directory) }
        return await panel.beginSheetModal(for: window) == .OK ? panel.url : nil
    }

    func show(_ error: Error) {
        guard let window = window() else { return }
        NSAlert(error: error).beginSheetModal(for: window)
    }
}
