import AppKit
import FlyderCore

/// Shows the Cmd+P picker over one window and keeps that window's file list (F27).
@MainActor
final class QuickOpen {
    private let lister: FileLister
    private let finder = FileFinder()
    /// The folder's files from the last listing, so the picker shows results instantly
    /// while a fresh listing runs.
    private var folderFiles: [String] = []
    private var view: QuickOpenView?

    init(lister: FileLister) {
        self.lister = lister
    }

    var isShown: Bool { view != nil }

    /// - Parameters:
    ///   - folder: the window's folder, or nil for a loose-file window (searches `openPaths` only).
    ///   - openPaths: absolute paths of the open tabs, shown first.
    ///   - open: called with the chosen absolute path.
    ///   - didClose: called after the picker closes, to give focus back.
    func show(over host: NSView, folder: String?, openPaths: [String], open: @escaping (String) -> Void, didClose: @escaping () -> Void) {
        if let view { return view.focus() }
        let view = QuickOpenView(placeholder: folder == nil ? "Search open files" : "Search files by name")
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: host.topAnchor),
            view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: host.trailingAnchor)
        ])
        self.view = view

        let prefix = folder.map { $0.hasSuffix("/") ? $0 : $0 + "/" }
        let pinned = openPaths.map { path in prefix.flatMap { path.hasPrefix($0) ? String(path.dropFirst($0.count)) : nil } ?? path }
        let finder = finder
        view.search = { [weak self] query in
            let files = folder == nil ? openPaths : self?.folderFiles ?? []
            return await Task.detached { finder.search(query, in: files, pinned: pinned) }.value
        }
        view.onOpen = { [weak self] match in
            self?.close(then: didClose)
            open(prefix.map { $0 + match.path } ?? match.path)
        }
        view.onClose = { [weak self] in self?.close(then: didClose) }
        view.focus()

        if let folder {
            Task { [weak self, lister] in
                guard let files = try? await lister.files(in: folder, includeIgnored: false), let self else { return }
                folderFiles = files.sorted()
                self.view?.refresh()
            }
        }
    }

    private func close(then didClose: () -> Void) {
        view?.removeFromSuperview()
        view = nil
        didClose()
    }
}
