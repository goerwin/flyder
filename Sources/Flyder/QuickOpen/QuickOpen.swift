import AppKit
import FlyderCore

/// Shows the Cmd+P picker over one window (F27).
@MainActor
final class QuickOpen {
    private let finder = FileFinder()
    private var view: QuickOpenView?

    var isShown: Bool { view != nil }

    /// - Parameters:
    ///   - index: the window's folder files, or nil for a loose-file window (searches `openPaths` only).
    ///   - openPaths: absolute paths of the open tabs, shown first.
    ///   - open: called with the chosen absolute path.
    ///   - didClose: called after the picker closes, to give focus back.
    func show(over host: NSView, index: FolderIndex?, openPaths: [String], open: @escaping (String) -> Void, didClose: @escaping () -> Void) {
        if let view { return view.focus() }
        let view = QuickOpenView(placeholder: index == nil ? "Search open files" : "Search files by name")
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: host.topAnchor),
            view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: host.trailingAnchor)
        ])
        self.view = view

        let pinned = openPaths.map { index?.relativePath(of: $0) ?? $0 }
        let finder = finder
        view.search = { query in
            // Shows the last listing right away; `refresh` below reruns the query when a fresh one lands.
            let files = index?.files ?? openPaths
            return await Task.detached { finder.search(query, in: files, pinned: pinned) }.value
        }
        view.onOpen = { [weak self] match in
            self?.close(then: didClose)
            open(index?.absolutePath(of: match.path) ?? match.path)
        }
        view.onClose = { [weak self] in self?.close(then: didClose) }
        view.focus()

        if let index {
            Task { [weak self] in
                await index.refresh()
                self?.view?.refresh()
            }
        }
    }

    private func close(then didClose: () -> Void) {
        view?.removeFromSuperview()
        view = nil
        didClose()
    }
}
