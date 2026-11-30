import AppKit
import FlyderCore

/// The file tree of a folder window (F25, F26): lists the folder, keeps the tree in step
/// with the disk and the active file, and runs the file actions started from it. Showing
/// it in the window is up to the window.
@MainActor
final class FileTreeController {
    let view: FileTreeView
    /// The folder's files, also searched by Cmd+P and the folder search.
    let index: FolderIndex
    /// Shown or hidden, width and expanded folders, saved in the session.
    private(set) var state: SidebarSession
    /// For the sheets that ask for names.
    weak var window: NSWindow?

    /// Opens a file (absolute path) as a tab, as a preview or for good.
    var open: ((_ path: String, _ preview: Bool) throws -> Void)?
    /// A file or folder was renamed or moved (absolute paths).
    var onMoved: ((_ source: String, _ destination: String) -> Void)?
    var onTrashed: ((String) -> Void)?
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
            guard let self, let window else { return false }
            return actions.move(absolute(path), into: absolute(folder), window: window) { moved($0, to: $1) }
        }
        view.onRename = { [weak self] path, name in
            guard let self, let window else { return nil }
            var renamed: String?
            actions.rename(absolute(path), to: name, window: window) { source, destination in
                renamed = index.relativePath(of: destination)
                moved(source, to: destination)
            }
            return renamed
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
        defer { SwitchBenchmark.markShown(since: clickTime) }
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
            let files = await index.refresh()
            let tree = await Task.detached { FileTree.build(from: files) }.value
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

    /// The file or folder selected in the tree while it has the keyboard (relative).
    var focusedPath: String? { view.focusedPath }

    /// Runs `action` on the tree's selection while the tree has the keyboard, like VS Code.
    /// False when it doesn't have the keyboard.
    func performOnSelection(_ action: (String) -> FileTreeView.FileAction) -> Bool {
        guard let path = focusedPath else { return false }
        perform(action(path))
        return true
    }

    func perform(_ action: FileTreeView.FileAction) {
        guard let window else { return }
        switch action {
        case .newFile(let folder):
            createFile(in: folder)
        case .newFolder(let folder):
            actions.newFolder(in: absolute(folder), window: window) { [weak self] _ in self?.reload() }
        case .revealInFinder(let path):
            actions.revealInFinder(absolute(path))
        case .copyPath(let path):
            actions.copyToClipboard(absolute(path))
        case .copyRelativePath(let path):
            actions.copyToClipboard(path.isEmpty ? "." : path)
        case .duplicate(let path, let isFolder):
            actions.duplicate(absolute(path), window: window) { [weak self] copy in
                guard let self else { return }
                reload()
                if !isFolder { openForGood(copy) }
            }
        case .rename(let path):
            rename(absolute(path))
        case .move(let path):
            move(absolute(path))
        case .trash(let path):
            trash(absolute(path))
        }
    }

    /// In place in the tree when the file shows there, like Cursor; otherwise in a sheet.
    func rename(_ path: String) {
        if state.isVisible, let relative = index.relativePath(of: path), view.beginRename(relative) { return }
        guard let window else { return }
        actions.rename(path, window: window) { [weak self] in self?.moved($0, to: $1) }
    }

    /// Asks for a new full path, which can be outside the folder.
    func move(_ path: String) {
        guard let window else { return }
        actions.move(path, window: window) { [weak self] in self?.moved($0, to: $1) }
    }

    func trash(_ path: String) {
        guard let window else { return }
        actions.trash(path, window: window) { [weak self] path in
            self?.onTrashed?(path)
            self?.reload()
        }
    }

    /// Asks for a name and creates the file in `folder` (relative), then opens it.
    func createFile(in folder: String) {
        guard let window else { return }
        lastNewFileFolder = folder
        actions.newFile(in: absolute(folder), window: window) { [weak self] path in
            self?.reload()
            self?.openForGood(path)
        }
    }

    /// Where Cmd+Option+N offers to create a file (F26).
    func newFileTargets(activeFile: String?) -> [NewFileTargets.Target] {
        NewFileTargets.targets(files: index.files, activeFile: activeFile.flatMap(index.relativePath(of:)), lastUsed: lastNewFileFolder)
    }

    private func openForGood(_ path: String) {
        do { try open?(path, false) } catch { presentError?(error) }
    }

    private func moved(_ source: String, to destination: String) {
        if let from = index.relativePath(of: source), let to = index.relativePath(of: destination) {
            view.pathDidMove(from: from, to: to)
        }
        onMoved?(source, destination)
        reload()
    }
}
