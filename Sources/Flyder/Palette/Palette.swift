import AppKit
import FlyderCore

/// The palette over one window, like VS Code's (see `PaletteQuery`): Cmd+P searches
/// files (F27), "name:12" opens a file at a line, a leading ">" (or Cmd+Shift+P)
/// switches to commands (F31), and ":12" goes to a line of the current file (F21).
@MainActor
final class Palette {
    enum Mode {
        case files, commands
    }

    static let commandPrefix = ">"

    /// Matches commands; they're few and fixed, so they don't need a swappable backend.
    private let finder = FileFinder()
    private let fileMatcher: FileMatcher
    private var view: PaletteView?
    /// Snapshot taken when the palette opens, while the editor still has focus, so
    /// commands like Copy are validated against the editor, not the search field.
    private var commands: [MenuCommand] = []
    /// Commands run from the palette, most recent first (app-wide), listed first like VS Code.
    private static var recentCommands: [String] = []

    var isShown: Bool { view != nil }
    /// The open palette is a `choose` list, not files and commands.
    private var isChoosing = false

    init(fileMatcher: FileMatcher) {
        self.fileMatcher = fileMatcher
    }

    /// - Parameters:
    ///   - index: the window's folder files, or nil for a loose-file window (searches `openPaths` only).
    ///   - openPaths: absolute paths of the open tabs, shown first after `recentPaths`.
    ///   - recentPaths: absolute paths opened recently, most recent first.
    ///   - open: called with the chosen file's absolute path, and a line to go to.
    ///   - goToLine: goes to a line of the current file; nil when there's no text to go to (an image, no tab).
    ///   - didClose: called after the palette closes, to give focus back.
    func show(
        _ mode: Mode, over host: NSView, index: FolderIndex?, openPaths: [String], recentPaths: [String],
        open: @escaping (String, Int?) -> Void, goToLine: ((Int) -> Void)?, didClose: @escaping () -> Void
    ) {
        let query = mode == .commands ? Self.commandPrefix : ""
        if isChoosing { view?.onClose?() }
        if let view { return view.setQuery(query) }
        commands = MenuCommands.available(in: NSApp.mainMenu, excluding: [
            #selector(WorkspaceWindowController.goToFile(_:)),
            #selector(WorkspaceWindowController.showCommandPalette(_:))
        ])
        let view = present(placeholder: index == nil
            ? "Search open files (> for commands, : to go to a line)"
            : "Search files by name (> for commands, : to go to a line)", over: host, didClose: didClose)

        view.search = { [weak self] query in
            guard let self else { return .now([]) }
            switch PaletteQuery(query) {
            case .commands(let text):
                return .now(commandRows(text))
            case .line(let line):
                guard let goToLine else { return .now([]) }
                guard let line else { return .now([PaletteView.Row(title: "Type a line number to go to") {}]) }
                return .now([PaletteView.Row(title: "Go to line \(line)") { goToLine(line) }])
            case .files(let text, let line):
                return fileRows(text, line: line, index: index, openPaths: openPaths, recentPaths: recentPaths, open: open)
            }
        }
        view.setQuery(query)

        if let index {
            Task { [weak self] in
                await index.refresh()
                self?.view?.refresh()
            }
        }
    }

    /// A list to pick from, like VS Code's quick pick. With an empty query it shows `rows` in
    /// order; typing filters the `searchable` ones by fuzzy match.
    func choose(
        _ rows: [PaletteView.Row], searchable: [PaletteView.Row], placeholder: String,
        over host: NSView, didClose: @escaping () -> Void
    ) {
        view?.onClose?()
        let view = present(placeholder: placeholder, over: host, didClose: didClose)
        isChoosing = true
        let finder = finder
        view.search = { query in
            guard !query.isEmpty else { return .now(rows) }
            let titles = searchable.map(\.title)
            let matches = finder.search(query, in: titles, limit: titles.count)
            let byTitle = Dictionary(searchable.map { ($0.title, $0) }, uniquingKeysWith: { first, _ in first })
            return .now(matches.compactMap { match in
                byTitle[match.path].map { row in
                    var row = row
                    row.highlights = match.highlights
                    return row
                }
            })
        }
        view.setQuery("")
    }

    /// Adds a palette over `host` that closes itself after a choice or Escape.
    private func present(placeholder: String, over host: NSView, didClose: @escaping () -> Void) -> PaletteView {
        let view = PaletteView(placeholder: placeholder)
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: host.topAnchor),
            view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: host.trailingAnchor)
        ])
        self.view = view
        view.onChoose = { [weak self] row in
            self?.close(then: didClose)
            row.run()
        }
        view.onClose = { [weak self] in self?.close(then: didClose) }
        view.focus()
        return view
    }

    private func commandRows(_ query: String) -> [PaletteView.Row] {
        let commands = commands
        let titles = commands.map(\.title)
        let finder = finder
        let recent = Self.recentCommands.filter(Set(titles).contains)
        let matches = finder.search(query, in: titles, pinned: recent, limit: titles.count)
        let byTitle = Dictionary(commands.map { ($0.title, $0) }, uniquingKeysWith: { first, _ in first })
        return matches.compactMap { match in
            guard let command = byTitle[match.path] else { return nil }
            return PaletteView.Row(title: command.title, highlights: match.highlights, shortcut: command.shortcut) {
                Self.recentCommands.removeAll { $0 == command.title }
                Self.recentCommands.insert(command.title, at: 0)
                command.run()
            }
        }
    }

    private func fileRows(
        _ query: String, line: Int?, index: FolderIndex?, openPaths: [String], recentPaths: [String],
        open: @escaping (String, Int?) -> Void
    ) -> PaletteView.Results {
        // Uses the last listing right away; `refresh` reruns the query when a fresh one lands.
        let files = index?.searchableFiles ?? openPaths
        // Like VS Code: recently opened files first (if they still exist and are in the folder).
        var seen = Set<String>()
        let pinned = (recentPaths.filter { FileManager.default.fileExists(atPath: $0) } + openPaths).compactMap { path -> String? in
            let shown = index == nil ? path : index?.relativePath(of: path)
            guard let shown, seen.insert(shown).inserted else { return nil }
            return shown
        }
        let matcher = fileMatcher
        if let matches = matcher.immediateMatches(for: query, in: files, pinned: pinned, limit: 50) {
            return .now(Self.fileRows(matches, line: line, index: index, open: open))
        }
        return .later {
            let matches = await Task.detached { try? await matcher.matches(for: query, in: files, pinned: pinned, limit: 50) }.value ?? []
            return Self.fileRows(matches, line: line, index: index, open: open)
        }
    }

    private static func fileRows(_ matches: [FileMatch], line: Int?, index: FolderIndex?, open: @escaping (String, Int?) -> Void) -> [PaletteView.Row] {
        matches.map { match in
            let path = match.path as NSString
            let name = path.lastPathComponent
            let nameStart = match.path.count - name.count
            // Only matches inside the file name are highlighted.
            let highlights = match.highlights.compactMap { range -> Range<Int>? in
                guard range.upperBound > nameStart else { return nil }
                return max(range.lowerBound - nameStart, 0)..<(range.upperBound - nameStart)
            }
            let folder = index == nil
                ? DisplayPath.string(for: path.deletingLastPathComponent, folder: nil)
                : path.deletingLastPathComponent
            let absolutePath = index?.absolutePath(of: match.path) ?? match.path
            return PaletteView.Row(
                title: name, highlights: highlights, detail: folder, shortcut: line.map { "line \($0)" } ?? "",
                toolTip: DisplayPath.string(for: absolutePath, folder: nil)
            ) {
                open(absolutePath, line)
            }
        }
    }

    private func close(then didClose: () -> Void) {
        view?.removeFromSuperview()
        view = nil
        isChoosing = false
        commands = []
        didClose()
    }
}
