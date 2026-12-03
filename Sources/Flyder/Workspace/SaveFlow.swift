import Foundation
import FlyderCore

/// Saving a window's tabs (F5, F17): Save, Save As, and the Save / Don't Save / Cancel
/// question before unsaved tabs close.
@MainActor
final class SaveFlow {
    /// A tab was saved; `newPath` after Save As.
    var didSave: ((_ id: UUID, _ newPath: String?) -> Void)?

    private let tabs: OpenTabs
    private let dialogs: Dialogs
    private let fileSystem: FileSystem
    /// Where Save As starts for a new file: the window's folder.
    private let folder: () -> String?

    init(tabs: OpenTabs, dialogs: Dialogs, fileSystem: FileSystem, folder: @escaping () -> String?) {
        self.tabs = tabs
        self.dialogs = dialogs
        self.fileSystem = fileSystem
        self.folder = folder
    }

    /// Cmd+S. A new file asks where to save it. True when saved.
    @discardableResult
    func save(_ id: UUID) async -> Bool {
        guard let document = tabs.document(id) else { return false }
        guard let url = document.url else { return await saveAs(id) }
        do {
            try tabs.save(id)
        } catch {
            // Its folder is gone (renamed, moved or deleted outside Flyder): offer Save As.
            let folder = url.deletingLastPathComponent().path
            guard fileSystem.stamp(of: folder) == nil else {
                dialogs.show(error)
                return false
            }
            return await dialogs.offerSaveAs(title: document.title) ? await saveAs(id) : false
        }
        didSave?(id, nil)
        return true
    }

    /// Cmd+Shift+S. True when saved.
    @discardableResult
    func saveAs(_ id: UUID) async -> Bool {
        guard let document = tabs.document(id),
              let url = await dialogs.saveLocation(name: document.url?.lastPathComponent ?? "Untitled.md", directory: folder())
        else { return false }
        do {
            try tabs.save(id, to: url)
        } catch {
            dialogs.show(error)
            return false
        }
        didSave?(id, url.path)
        return true
    }

    /// Asks Save / Don't Save / Cancel for the tabs' unsaved documents (read first if they were
    /// restored and not shown). True when they can close: saved or discarded.
    func confirmClosing(_ ids: [UUID]) async -> Bool {
        let unsaved = ids.filter { id in
            tabs.list.tabs.first { $0.id == id }.flatMap(tabs.document(loading:))?.isDirty == true
        }
        guard !unsaved.isEmpty else { return true }
        switch await dialogs.confirmSave(of: unsaved.compactMap { tabs.document($0)?.title }) {
        case .save:
            for id in unsaved where !(await save(id)) { return false }
            return true
        case .dontSave:
            unsaved.forEach(tabs.keepDiscardedText)
            return true
        case .cancel:
            return false
        }
    }
}
