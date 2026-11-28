import AppKit
import FlyderCore

/// Runs folder searches for the panel (F28): waits for a pause in typing, cancels
/// the previous search when the query changes, and stops at `limit` matches.
@MainActor
final class FolderSearch {
    static let limit = 2000
    static let typingPause: Duration = .milliseconds(150)

    let view = SearchPanelView()
    private let searcher: ContentSearcher
    /// Changes when the folder is renamed or moved outside Flyder (F23).
    var folder: String
    /// Also search gitignored files (F32).
    var includeIgnored = false
    /// Open files with unsaved changes (relative path -> text), searched instead of the disk.
    var unsavedFiles: () -> [String: String] = { [:] }
    private var task: Task<Void, Never>?

    init(searcher: ContentSearcher, folder: String) {
        self.searcher = searcher
        self.folder = folder
        view.onSearch = { [weak self] options in self?.search(options) }
    }

    private func search(_ options: SearchOptions) {
        var options = options
        options.includeIgnored = includeIgnored
        task?.cancel()
        guard !options.text.isEmpty else {
            view.show(SearchResults())
            return
        }
        view.showSearching()
        task = Task { [searcher, folder, view, unsavedFiles] in
            do {
                try await Task.sleep(for: Self.typingPause)
                let results = try await searcher.search(options, in: folder, unsaved: unsavedFiles(), limit: Self.limit)
                view.show(results)
            } catch is CancellationError {
                // A newer search replaced this one.
            } catch {
                view.showError(error.localizedDescription)
            }
        }
    }
}
