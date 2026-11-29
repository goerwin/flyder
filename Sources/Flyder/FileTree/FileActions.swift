import AppKit
import FlyderCore

/// Runs file actions from the sidebar and the File menu (F26): asks for names in a
/// sheet, does the work through the `FileSystem` port, and reports what changed.
@MainActor
struct FileActions {
    let fileSystem: FileSystem

    /// Asks for a name and creates an empty file in `folder`.
    func newFile(in folder: String, window: NSWindow, created: @escaping (String) -> Void) {
        askName(title: "New File", message: "Name the new file.", initial: "Untitled.md", window: window) { name in
            let path = (folder as NSString).appendingPathComponent(name)
            try fileSystem.createFile(at: path)
            created(path)
        }
    }

    /// Asks for a name and creates an empty folder in `folder`.
    func newFolder(in folder: String, window: NSWindow, created: @escaping (String) -> Void) {
        askName(title: "New Folder", message: "Name the new folder.", initial: "New Folder", window: window) { name in
            let path = (folder as NSString).appendingPathComponent(name)
            try fileSystem.createFolder(at: path)
            created(path)
        }
    }

    /// Copies the file or folder next to itself, named like Finder does ("notes copy.md").
    func duplicate(_ path: String, window: NSWindow, created: (String) -> Void) {
        let parent = (path as NSString).deletingLastPathComponent
        let name = FileNaming.copyName(of: (path as NSString).lastPathComponent) { candidate in
            fileSystem.stamp(of: (parent as NSString).appendingPathComponent(candidate)) != nil
        }
        let destination = (parent as NSString).appendingPathComponent(name)
        do {
            try fileSystem.copy(path, to: destination)
            created(destination)
        } catch {
            window.presentError(error)
        }
    }

    /// Opens a Finder window with `path` selected.
    func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    /// Puts `text` (a path) on the clipboard.
    func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Asks for a new name and renames the file or folder at `path`.
    func rename(_ path: String, window: NSWindow, moved: @escaping (_ from: String, _ to: String) -> Void) {
        let name = (path as NSString).lastPathComponent
        askName(title: "Rename", message: "Enter a new name for \"\(name)\".", initial: name, window: window) { newName in
            _ = try move(path, to: newName, moved: moved)  // the same name: nothing to do
        }
    }

    /// Renames the file or folder at `path` to `name` (typed in the sidebar). Errors are shown.
    /// Returns false if it wasn't renamed.
    @discardableResult
    func rename(_ path: String, to name: String, window: NSWindow, moved: (_ from: String, _ to: String) -> Void) -> Bool {
        do {
            return try move(path, to: try FileNaming.validate(name), moved: moved)
        } catch {
            window.presentError(error)
            return false
        }
    }

    private func move(_ path: String, to name: String, moved: (_ from: String, _ to: String) -> Void) throws -> Bool {
        guard name != (path as NSString).lastPathComponent else { return false }
        let destination = ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(name)
        try fileSystem.move(path, to: destination)
        moved(path, destination)
        return true
    }

    /// Moves the file or folder at `path` into `folder` (dragged in the sidebar). Errors are
    /// shown. Returns false if it wasn't moved.
    @discardableResult
    func move(_ path: String, into folder: String, window: NSWindow, moved: (_ from: String, _ to: String) -> Void) -> Bool {
        let destination = (folder as NSString).appendingPathComponent((path as NSString).lastPathComponent)
        do {
            try fileSystem.move(path, to: destination)
            moved(path, destination)
            return true
        } catch {
            window.presentError(error)
            return false
        }
    }

    /// Moves `path` to the Trash. No confirmation: it can be put back from the Trash.
    func trash(_ path: String, window: NSWindow, trashed: (String) -> Void) {
        do {
            try fileSystem.trash(path)
            trashed(path)
        } catch {
            window.presentError(error)
        }
    }

    /// Shows a sheet with a text field. The file name part before the extension starts
    /// selected, like Finder. `apply` runs with the validated name; its errors are shown.
    private func askName(title: String, message: String, initial: String, window: NSWindow, apply: @escaping (String) throws -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: title == "Rename" ? "Rename" : "Create")
        // Folders have no extension to leave out of the selection.
        let selectsWholeName = title == "New Folder"
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: initial)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        field.setAccessibilityLabel("Name")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            do {
                try apply(try FileNaming.validate(field.stringValue))
            } catch {
                window.presentError(error)
            }
        }
        let stem = selectsWholeName ? (initial as NSString).length : ((initial as NSString).deletingPathExtension as NSString).length
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: stem)
    }
}
