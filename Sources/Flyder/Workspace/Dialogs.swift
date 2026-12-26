import AppKit

/// The questions a window asks (saving, closing, file actions) and its errors, as a port so
/// tests can answer them.
@MainActor
protocol Dialogs {
    /// Save / Don't Save / Cancel, for unsaved files about to close.
    func confirmSave(of titles: [String]) async -> SaveChoice
    /// The file's folder no longer exists. True: the user chose Save As.
    func offerSaveAs(title: String) async -> Bool
    /// Where to save, starting from `name` in `directory`. Nil: cancelled.
    func saveLocation(name: String, directory: String?) async -> URL?
    /// A destructive action, like Delete: true when `button` was pressed.
    /// `key`: with Cmd, presses the button (it's never the default, as it destroys something).
    func confirm(_ title: String, message: String, button: String, key: String) async -> Bool
    /// A text field holding `initial`, with `selection` selected: what was typed, or nil when cancelled.
    func ask(_ title: String, message: String, initial: String, selection: NSRange, button: String, label: String, width: CGFloat) async -> String?
    func show(_ error: Error)
}

enum SaveChoice {
    case save, dontSave, cancel
}

/// `Dialogs` as sheets on a window.
@MainActor
final class SheetDialogs: Dialogs {
    weak var window: NSWindow?

    func confirmSave(of titles: [String]) async -> SaveChoice {
        guard let window else { return .cancel }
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
        guard let window else { return false }
        let alert = NSAlert()
        alert.messageText = "Can't save \"\(title)\""
        alert.informativeText = "Its folder no longer exists. It may have been renamed, moved or deleted outside Flyder. Your changes are kept."
        alert.addButton(withTitle: "Save As...")
        alert.addButton(withTitle: "Cancel")
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    func saveLocation(name: String, directory: String?) async -> URL? {
        guard let window else { return nil }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        if let directory { panel.directoryURL = URL(fileURLWithPath: directory) }
        return await panel.beginSheetModal(for: window) == .OK ? panel.url : nil
    }

    /// macOS never makes a destructive button the default, so, like Finder's Delete (Cmd+D),
    /// Cmd and `key` press it.
    func confirm(_ title: String, message: String, button: String, key: String) async -> Bool {
        guard let window else { return false }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        let destructive = alert.addButton(withTitle: button)
        destructive.hasDestructiveAction = true
        destructive.keyEquivalent = key
        destructive.keyEquivalentModifierMask = .command
        alert.addButton(withTitle: "Cancel")
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    func ask(_ title: String, message: String, initial: String, selection: NSRange, button: String, label: String, width: CGFloat) async -> String? {
        guard let window else { return nil }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        let field = PreselectedField(initial, selection: selection)
        field.frame = NSRect(x: 0, y: 0, width: width, height: 24)
        field.setAccessibilityLabel(label)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { response in
                continuation.resume(returning: response == .alertFirstButtonReturn ? field.stringValue : nil)
            }
        }
    }

    /// App-wide while the window isn't on screen yet (e.g. a new window for a file that can't be read).
    func show(_ error: Error) {
        guard let window, window.isVisible else {
            NSApp.presentError(error)
            return
        }
        NSAlert(error: error).beginSheetModal(for: window)
    }
}

/// A text field that starts with only part of its text selected. macOS selects all of it when the
/// keyboard arrives, which can be after the sheet was asked for (another one is still closing).
@MainActor
private final class PreselectedField: NSTextField {
    private var initial = ""
    private var selection = NSRange()

    convenience init(_ initial: String, selection: NSRange) {
        self.init(string: initial)
        self.initial = initial
        self.selection = selection
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        // A long path shows its end, where the selected name is.
        if accepted, stringValue == initial, let editor = currentEditor() {
            editor.selectedRange = selection
            editor.scrollRangeToVisible(selection)
        }
        return accepted
    }
}
