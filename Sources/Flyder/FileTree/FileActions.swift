import AppKit
import FlyderCore

/// Runs a window's file actions, from the sidebar and the File menu (F26): asks for names in
/// a sheet on the window, does the work through the `FileSystem` port, and reports what was
/// moved or trashed.
@MainActor
final class FileActions {
    let fileSystem: FileSystem
    /// For the sheets that ask for names and confirm.
    weak var window: NSWindow?
    /// A file or folder was renamed or moved (absolute paths).
    var onMoved: ((_ from: String, _ to: String) -> Void)?
    /// A file or folder was moved to the Trash.
    var onTrashed: ((String) -> Void)?

    init(fileSystem: FileSystem) {
        self.fileSystem = fileSystem
    }

    /// Asks for a name and creates an empty file in `folder`.
    func newFile(in folder: String, created: @escaping (String) -> Void) {
        askName(title: "New File", message: "Name the new file.", initial: "Untitled.md") { [fileSystem] name in
            let path = (folder as NSString).appendingPathComponent(name)
            try fileSystem.createFile(at: path)
            created(path)
        }
    }

    /// Asks for a name and creates an empty folder in `folder`.
    func newFolder(in folder: String, created: @escaping (String) -> Void) {
        askName(title: "New Folder", message: "Name the new folder.", initial: "New Folder") { [fileSystem] name in
            let path = (folder as NSString).appendingPathComponent(name)
            try fileSystem.createFolder(at: path)
            created(path)
        }
    }

    /// Copies the file or folder next to itself, named like Finder does ("notes copy.md").
    func duplicate(_ path: String, created: (String) -> Void) {
        let parent = (path as NSString).deletingLastPathComponent
        let name = FileNaming.copyName(of: (path as NSString).lastPathComponent) { candidate in
            fileSystem.stamp(of: (parent as NSString).appendingPathComponent(candidate)) != nil
        }
        let destination = (parent as NSString).appendingPathComponent(name)
        do {
            try fileSystem.copy(path, to: destination)
            created(destination)
        } catch {
            window?.presentError(error)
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
    func rename(_ path: String) {
        let name = (path as NSString).lastPathComponent
        askName(title: "Rename", message: "Enter a new name for \"\(name)\".", initial: name) { [weak self] newName in
            _ = try self?.move(path, toName: newName)  // the same name: nothing to do
        }
    }

    /// Renames the file or folder at `path` to `name` (typed in the sidebar). Errors are shown.
    /// Returns the new path, or nil if it wasn't renamed.
    func rename(_ path: String, to name: String) -> String? {
        do {
            return try move(path, toName: try FileNaming.validate(name))
        } catch {
            window?.presentError(error)
            return nil
        }
    }

    /// Nil when `name` is already the item's name.
    private func move(_ path: String, toName name: String) throws -> String? {
        guard name != (path as NSString).lastPathComponent else { return nil }
        let destination = ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(name)
        try fileSystem.move(path, to: destination)
        onMoved?(path, destination)
        return destination
    }

    /// Moves the file or folder at `path` into `folder` (dragged in the sidebar). Errors are
    /// shown. Returns false if it wasn't moved.
    @discardableResult
    func move(_ path: String, into folder: String) -> Bool {
        let destination = (folder as NSString).appendingPathComponent((path as NSString).lastPathComponent)
        do {
            try fileSystem.move(path, to: destination)
            onMoved?(path, destination)
            return true
        } catch {
            window?.presentError(error)
            return false
        }
    }

    /// Asks first, then moves `path` to the Trash.
    func trash(_ path: String) {
        let name = (path as NSString).lastPathComponent
        let inside = isFolder(path) ? "It and everything in it go to the Trash" : "It goes to the Trash"
        confirm("Delete \"\(name)\"?", message: "\(inside), where you can restore it.", button: "Delete") { [weak self] in
            guard let self else { return }
            try fileSystem.trash(path)
            onTrashed?(path)
        }
    }

    /// Asks for a new full path (anywhere, even outside the folder) and moves the file or folder
    /// there, creating missing folders. An existing folder's path moves the item inside it, like
    /// `mv`. Replacing an existing item asks first and puts it in the Trash.
    func move(_ path: String) {
        let shown = DisplayPath.string(for: path, folder: nil)
        let name = (path as NSString).lastPathComponent
        let stem = isFolder(path) ? name : (name as NSString).deletingPathExtension
        let selection = NSRange(location: (shown as NSString).length - (name as NSString).length, length: (stem as NSString).length)
        ask(title: "Move", message: "Enter the full path to move \"\(name)\" to. Missing folders are created.",
            initial: shown, button: "Move", label: "Path", width: 520, selection: selection) { [weak self] typed in
            guard let self else { return }
            var destination = try PathMove.destination(typed: typed, from: path)
            if destination != path, isFolder(destination), !isSameItem(path, destination) {
                destination = (destination as NSString).appendingPathComponent(name)
            }
            guard destination != path else { return }
            let finish = { [self] in
                try createMissingFolders(for: destination)
                try fileSystem.move(path, to: destination)
                onMoved?(path, destination)
            }
            // The same item under another case ("a.md" -> "A.md") on a case-insensitive disk isn't a replace.
            guard fileSystem.stamp(of: destination) != nil, !isSameItem(path, destination) else { return try finish() }
            let existing = (destination as NSString).lastPathComponent
            let folder = DisplayPath.string(for: (destination as NSString).deletingLastPathComponent, folder: nil)
            confirm("Replace \"\(existing)\"?", message: "\"\(existing)\" already exists in \"\(folder)\". It goes to the Trash, where you can restore it.",
                    button: "Replace") { [fileSystem] in
                try fileSystem.trash(destination)
                try finish()
            }
        }
    }

    private func isFolder(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        return fileSystem.contents(of: (path as NSString).deletingLastPathComponent).first { $0.name == name }?.isFolder == true
    }

    private func isSameItem(_ path: String, _ other: String) -> Bool {
        guard let a = fileSystem.stamp(of: path), let b = fileSystem.stamp(of: other) else { return false }
        return a.device == b.device && a.fileNumber == b.fileNumber
    }

    /// Creates the folders above `path` that don't exist yet, top first.
    private func createMissingFolders(for path: String) throws {
        var missing: [String] = []
        var folder = (path as NSString).deletingLastPathComponent
        while fileSystem.stamp(of: folder) == nil, folder != "/" {
            missing.append(folder)
            folder = (folder as NSString).deletingLastPathComponent
        }
        for folder in missing.reversed() { try fileSystem.createFolder(at: folder) }
    }

    /// A sheet for a destructive action: `button` runs `action` (its errors are shown), Cancel or Escape doesn't.
    /// macOS never makes a destructive button the default, so, like Finder's Delete (Cmd+D), Cmd and
    /// the button's first letter press it.
    private func confirm(_ title: String, message: String, button: String, action: @escaping () throws -> Void) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        let destructive = alert.addButton(withTitle: button)
        destructive.hasDestructiveAction = true
        destructive.keyEquivalent = String(button.prefix(1)).lowercased()
        destructive.keyEquivalentModifierMask = .command
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            do { try action() } catch { window.presentError(error) }
        }
    }

    /// Shows a sheet asking for a name. The file name part before the extension starts
    /// selected, like Finder. `apply` runs with the validated name; its errors are shown.
    private func askName(title: String, message: String, initial: String, apply: @escaping (String) throws -> Void) {
        // Folders have no extension to leave out of the selection.
        let stem = title == "New Folder" ? initial : (initial as NSString).deletingPathExtension
        ask(title: title, message: message, initial: initial, button: title == "Rename" ? "Rename" : "Create", label: "Name",
            width: 260, selection: NSRange(location: 0, length: (stem as NSString).length)) { name in
            try apply(try FileNaming.validate(name))
        }
    }

    /// Shows a sheet with a text field holding `initial`, with `selection` selected. `apply`
    /// runs with what was typed when `button` is pressed; its errors are shown.
    private func ask(
        title: String, message: String, initial: String, button: String, label: String, width: CGFloat,
        selection: NSRange, apply: @escaping (String) throws -> Void
    ) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: initial)
        field.frame = NSRect(x: 0, y: 0, width: width, height: 24)
        field.setAccessibilityLabel(label)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            do {
                try apply(field.stringValue)
            } catch {
                window.presentError(error)
            }
        }
        field.currentEditor()?.selectedRange = selection
    }
}
