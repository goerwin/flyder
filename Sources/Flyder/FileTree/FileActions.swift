import AppKit
import FlyderCore

/// Runs a window's file actions, from the sidebar and the File menu (F26): asks for names
/// and confirmations through `Dialogs`, does the work through the `FileSystem` port, and
/// reports what was moved or trashed. Errors are shown through `Dialogs` too.
@MainActor
final class FileActions {
    let fileSystem: FileSystem
    private let dialogs: Dialogs
    /// A file or folder was renamed or moved (absolute paths).
    var onMoved: ((_ from: String, _ to: String) -> Void)?
    /// A file or folder was moved to the Trash.
    var onTrashed: ((String) -> Void)?

    init(fileSystem: FileSystem, dialogs: Dialogs) {
        self.fileSystem = fileSystem
        self.dialogs = dialogs
    }

    /// Asks for a name and creates an empty file in `folder`.
    func newFile(in folder: String, created: @escaping (String) -> Void) {
        run { [self] in
            guard let name = try await askName("New File", message: "Name the new file.", initial: "Untitled.md", button: "Create") else { return }
            let path = (folder as NSString).appendingPathComponent(name)
            try fileSystem.createFile(at: path)
            created(path)
        }
    }

    /// Asks for a name and creates an empty folder in `folder`.
    func newFolder(in folder: String, created: @escaping (String) -> Void) {
        run { [self] in
            guard let name = try await askName("New Folder", message: "Name the new folder.", initial: "New Folder", button: "Create", isFolder: true)
            else { return }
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
            dialogs.show(error)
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
        run { [self] in
            guard let newName = try await askName("Rename", message: "Enter a new name for \"\(name)\".", initial: name, button: "Rename",
                                              isFolder: isFolder(path)) else { return }
            _ = try move(path, toName: newName)  // the same name: nothing to do
        }
    }

    /// Renames the file or folder at `path` to `name` (typed in the sidebar). Errors are shown.
    /// Returns the new path, or nil if it wasn't renamed.
    func rename(_ path: String, to name: String) -> String? {
        do {
            return try move(path, toName: try FileNaming.validate(name))
        } catch {
            dialogs.show(error)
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
            dialogs.show(error)
            return false
        }
    }

    /// Asks first, then moves `path` to the Trash.
    func trash(_ path: String) {
        let name = (path as NSString).lastPathComponent
        let inside = isFolder(path) ? "It and everything in it go to the Trash" : "It goes to the Trash"
        run { [self] in
            guard await dialogs.confirm("Delete \"\(name)\"?", message: "\(inside), where you can restore it.", button: "Delete") else { return }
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
        run { [self] in
            guard let typed = await dialogs.ask(
                "Move", message: "Enter the full path to move \"\(name)\" to. Missing folders are created.",
                initial: shown, selection: selection, button: "Move", label: "Path", width: 520
            ) else { return }
            var destination = try PathMove.destination(typed: typed, from: path)
            if destination != path, isFolder(destination), !isSameItem(path, destination) {
                destination = (destination as NSString).appendingPathComponent(name)
            }
            guard destination != path else { return }
            // The same item under another case ("a.md" -> "A.md") on a case-insensitive disk isn't a replace.
            if fileSystem.stamp(of: destination) != nil, !isSameItem(path, destination) {
                let existing = (destination as NSString).lastPathComponent
                let folder = DisplayPath.string(for: (destination as NSString).deletingLastPathComponent, folder: nil)
                guard await dialogs.confirm(
                    "Replace \"\(existing)\"?", message: "\"\(existing)\" already exists in \"\(folder)\". It goes to the Trash, where you can restore it.",
                    button: "Replace"
                ) else { return }
                try fileSystem.trash(destination)
            }
            try createMissingFolders(for: destination)
            try fileSystem.move(path, to: destination)
            onMoved?(path, destination)
        }
    }

    private func isFolder(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        return fileSystem.contents(of: (path as NSString).deletingLastPathComponent).first { $0.name == name }?.isFolder == true
    }

    private func isSameItem(_ path: String, _ other: String) -> Bool {
        guard let a = fileSystem.stamp(of: path), let b = fileSystem.stamp(of: other) else { return false }
        return a.isSameFile(as: b)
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

    /// Asks for a name, with the part before the extension selected, like Finder. Nil when cancelled.
    private func askName(_ title: String, message: String, initial: String, button: String, isFolder: Bool = false) async throws -> String? {
        // Folders have no extension to leave out of the selection.
        let stem = isFolder ? initial : (initial as NSString).deletingPathExtension
        let name = await dialogs.ask(
            title, message: message, initial: initial, selection: NSRange(location: 0, length: (stem as NSString).length),
            button: button, label: "Name", width: 260
        )
        return try name.map { try FileNaming.validate($0) }
    }

    /// Runs `work` now (so a question shows before the next key is handled), showing its errors.
    private func run(_ work: @escaping () async throws -> Void) {
        Task.immediate { [dialogs] in
            do { try await work() } catch { dialogs.show(error) }
        }
    }
}
