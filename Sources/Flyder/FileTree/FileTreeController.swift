import AppKit
import FlyderCore

/// The file tree of a folder window (F25, F26): lists the folder, keeps the tree in step
/// with the disk and the active file, and starts file actions from its rows (the window's
/// `FileActions` runs them and reports what moved). Showing it in the window is up to the window.
@MainActor
final class FileTreeController {
    let view: FileTreeView
    /// The folder's files, also searched by Cmd+P and the folder search.
    let index: FolderIndex
    /// Shown or hidden, width and expanded folders, saved in the session.
    private(set) var state: SidebarSession

    /// Opens a file (absolute path) as a tab, as a preview or for good.
    var open: ((_ path: String, _ preview: Bool) throws -> Void)?
    /// Something saved in the session changed.
    var onChange: (() -> Void)?
    var presentError: ((Error) -> Void)?

    private let actions: FileActions
    private let fileSystem: FileSystem
    private var isFolderGone = false
    /// The folder "New File..." used last (relative; "" is the root).
    private var lastNewFileFolder: String?

    init(folder: String, session: SidebarSession?, lister: FileLister, actions: FileActions, fileSystem: FileSystem) {
        state = session ?? SidebarSession()
        index = FolderIndex(folder: folder, lister: lister)
        view = FileTreeView(folder: folder, expanded: Set(state.expanded))
        self.actions = actions
        self.fileSystem = fileSystem
        view.onOpen = { [weak self] path, preview in self?.open(path, preview: preview) }
        view.onExpandedChange = { [weak self] in
            guard let self else { return }
            state.expanded = view.expanded.sorted()
            onChange?()
        }
        view.onFileAction = { [weak self] action in self?.perform(action) }
        view.onMove = { [weak self] path, folder in
            guard let self else { return false }
            return actions.move(absolute(path), into: absolute(folder))
        }
        view.onRename = { [weak self] path, name in
            guard let self, let destination = actions.rename(absolute(path), to: name) else { return nil }
            return index.relativePath(of: destination)
        }
        view.readFolder = { [weak self] folder in
            guard let self else { return [] }
            return fileSystem.contents(of: absolute(folder))
        }
    }

    /// "" is the folder itself.
    private func absolute(_ relative: String) -> String {
        relative.isEmpty ? index.folder : index.absolutePath(of: relative)
    }

    private func open(_ relative: String, preview: Bool) {
        let clickTime = SwitchBenchmark.eventTime
        defer { SwitchBenchmark.markShown(relative, since: clickTime) }
        do {
            try open?(absolute(relative), preview)
            // A single click previews and keeps the keyboard in the tree, like VS Code.
            if preview { view.focus() }
        } catch {
            presentError?(error)
        }
    }

    // MARK: Showing

    /// Lists the folder again and redraws the tree: when something changes on disk, the
    /// window becomes active, or the tree is shown.
    func reload() {
        guard state.isVisible, !isFolderGone else { return }
        Task {
            let listing = await index.refresh()
            let tree = await Task.detached { FileTree.build(files: listing.files, folders: listing.folders) }.value
            view.show(tree)
        }
    }

    /// Cmd+B (F25).
    func toggle() {
        state.isVisible.toggle()
        reload()
        onChange?()
    }

    /// The user dragged the sidebar's edge.
    func resized(to width: Double) {
        state.width = width
        onChange?()
    }

    /// Selects the active tab's file (absolute path), if it's in the folder.
    func reveal(_ path: String?) {
        view.reveal(path.flatMap(index.relativePath(of:)))
    }

    func focus() { view.focus() }

    /// The window's folder was renamed or moved outside Flyder (F23).
    func folderDidMove(to folder: String) {
        index.folder = folder
        view.title = (folder as NSString).lastPathComponent
        reload()
    }

    /// The window's folder was deleted, or came back (F23).
    func setFolderGone(_ gone: Bool) {
        guard gone != isFolderGone else { return }
        isFolderGone = gone
        view.showMessage(gone ? "This folder was deleted or moved to the Trash. Unsaved changes are kept." : nil)
        reload()
    }

    // MARK: File actions (F26)

    /// The file or folder selected in the tree while it has the keyboard (absolute).
    var focusedPath: String? { view.focusedPath.map(absolute) }

    private func perform(_ action: FileTreeView.FileAction) {
        switch action {
        case .newFile(let folder):
            createFile(in: folder)
        case .newFolder(let folder):
            actions.newFolder(in: absolute(folder)) { [weak self] _ in self?.reload() }
        case .revealInFinder(let path):
            actions.revealInFinder(absolute(path))
        case .copyPath(let path):
            actions.copyToClipboard(absolute(path))
        case .copyRelativePath(let path):
            actions.copyToClipboard(path.isEmpty ? "." : path)
        case .duplicate(let path, let isFolder):
            actions.duplicate(absolute(path)) { [weak self] copy in
                guard let self else { return }
                reload()
                if !isFolder { openForGood(copy) }
            }
        case .rename(let path):
            if !view.beginRename(path) { actions.rename(absolute(path)) }
        case .move(let path):
            actions.move(absolute(path))
        case .trash(let path):
            actions.trash(absolute(path))
        }
    }

    /// Edits the name of `path` (absolute) in its row, like Cursor. False when the tree
    /// doesn't show it (hidden, or outside the folder).
    func beginRename(_ path: String) -> Bool {
        guard state.isVisible, let relative = index.relativePath(of: path) else { return false }
        return view.beginRename(relative)
    }

    /// Asks for a name and creates the file in `folder` (relative), then opens it.
    func createFile(in folder: String) {
        lastNewFileFolder = folder
        actions.newFile(in: absolute(folder)) { [weak self] path in
            self?.reload()
            self?.openForGood(path)
        }
    }

    /// Where Cmd+Option+N offers to create a file (F26).
    func newFileTargets(activeFile: String?) -> [NewFileTargets.Target] {
        NewFileTargets.targets(folders: index.folders, activeFile: activeFile.flatMap(index.relativePath(of:)), lastUsed: lastNewFileFolder)
    }

    private func openForGood(_ path: String) {
        do { try open?(path, false) } catch { presentError?(error) }
    }

    /// A file or folder was renamed or moved, from any window: expanded folders follow it,
    /// and the tree is listed again if it's affected.
    func pathDidMove(from source: String, to destination: String) {
        let from = index.relativePath(of: source), to = index.relativePath(of: destination)
        if let from, let to { view.pathDidMove(from: from, to: to) }
        if from != nil || to != nil { reload() }
    }

    /// A file or folder was moved to the Trash, from any window.
    func pathWasTrashed(_ path: String) {
        if index.relativePath(of: path) != nil { reload() }
    }
}
