import Foundation

/// Everything needed to bring Flyder back exactly as it was (F2, F3).
public struct Session: Codable, Equatable, Sendable {
    public var windows: [WindowSession]
    public var recents: RecentItems
    /// Nil in sessions saved before zoom and the wrap toggle existed.
    public var view: ViewState?
    /// Unsaved text of files, by path. It outlives the file's tab and window: opening the
    /// file again, in any window, brings it back. Untitled tabs keep theirs in `tabStates`.
    public var unsavedFiles: [String: UnsavedText]

    public init(
        windows: [WindowSession] = [], recents: RecentItems = RecentItems(), view: ViewState? = nil,
        unsavedFiles: [String: UnsavedText] = [:]
    ) {
        self.windows = windows
        self.recents = recents
        self.view = view
        self.unsavedFiles = unsavedFiles
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        windows = try container.decode([WindowSession].self, forKey: .windows)
        recents = try container.decode(RecentItems.self, forKey: .recents)
        view = try container.decodeIfPresent(ViewState.self, forKey: .view)
        unsavedFiles = try container.decodeIfPresent([String: UnsavedText].self, forKey: .unsavedFiles) ?? [:]
    }

    /// The backups of unsaved text this session refers to.
    public var backupIDs: Set<UUID> {
        Set(windows.flatMap { $0.tabStates.values.compactMap(\.unsaved?.backup) } + unsavedFiles.values.map(\.backup))
    }

    /// The windows to bring back at launch. Opened with files or folders, Flyder shows only
    /// those, plus windows holding unsaved untitled text, which exists nowhere else.
    public func windowsToRestore(openingPaths: Bool) -> [WindowSession] {
        let windows = windows.filter { !$0.tabs.tabs.isEmpty || $0.folder != nil }
        return openingPaths ? windows.filter(\.hasUnsavedUntitledText) : windows
    }

    /// Sessions saved before `unsavedFiles` existed kept a file's unsaved text in its tab.
    mutating func moveUnsavedTextToFiles() {
        for index in windows.indices {
            for tab in windows[index].tabs.tabs {
                guard let path = tab.path, let unsaved = windows[index].tabStates[tab.id]?.unsaved else { continue }
                unsavedFiles[path] = unsaved
                windows[index].tabStates[tab.id]?.unsaved = nil
            }
        }
    }
}

/// Font zoom and the word wrap toggle (F24), for all windows, on top of the config file.
public struct ViewState: Codable, Equatable, Sendable {
    /// Points added to the config's font size (Cmd+= / Cmd+-).
    public var fontZoom: Double
    /// Option+Z. Nil: the config's `wrap`.
    public var wrap: Bool?

    public init(fontZoom: Double = 0, wrap: Bool? = nil) {
        self.fontZoom = fontZoom
        self.wrap = wrap
    }

    /// The editor settings with zoom and wrap applied. The font size stays within the allowed sizes.
    public func applied(to editor: EditorConfig) -> EditorConfig {
        var editor = editor
        editor.fontSize = min(max(editor.fontSize + fontZoom, Config.fontSizes.lowerBound), Config.fontSizes.upperBound)
        editor.wrap = wrap ?? editor.wrap
        return editor
    }

    /// Zooms by `step` points, but not past the allowed font sizes.
    public mutating func zoom(by step: Double, base fontSize: Double) {
        let size = min(max(fontSize + fontZoom + step, Config.fontSizes.lowerBound), Config.fontSizes.upperBound)
        fontZoom = size - fontSize
    }
}

public struct WindowSession: Codable, Equatable, Sendable {
    public var id: UUID
    public var folder: String?
    /// x, y, width, height in screen coordinates.
    public var frame: [Double]?
    public var tabs: TabList
    public var tabStates: [UUID: TabSession]
    /// Nil in sessions saved before the sidebar existed.
    public var sidebar: SidebarSession?
    /// Files shown in the window, most recent first, for Cmd+P. Nil in older sessions.
    public var recentPaths: [String]?

    public init(
        id: UUID = UUID(), folder: String? = nil, frame: [Double]? = nil, tabs: TabList = TabList(),
        tabStates: [UUID: TabSession] = [:], sidebar: SidebarSession? = nil, recentPaths: [String]? = nil
    ) {
        self.id = id
        self.folder = folder
        self.frame = frame
        self.tabs = tabs
        self.tabStates = tabStates
        self.sidebar = sidebar
        self.recentPaths = recentPaths
    }

    public var hasUnsavedUntitledText: Bool {
        tabs.tabs.contains { $0.path == nil && tabStates[$0.id]?.unsaved != nil }
    }
}

/// Sidebar state of a folder window (F25).
public struct SidebarSession: Codable, Equatable, Sendable {
    public var isVisible: Bool
    public var width: Double
    /// Expanded folders, relative to the window's folder.
    public var expanded: [String]

    public init(isVisible: Bool = true, width: Double = 240, expanded: [String] = []) {
        self.isVisible = isVisible
        self.width = width
        self.expanded = expanded
    }
}

public struct TabSession: Codable, Equatable, Sendable {
    /// Unsaved changes (hot exit). nil when the tab matches the file on disk.
    public var unsaved: UnsavedText?
    public var selection: Int
    public var scrollY: Double

    public init(unsaved: UnsavedText? = nil, selection: Int = 0, scrollY: Double = 0) {
        self.unsaved = unsaved
        self.selection = selection
        self.scrollY = scrollY
    }

    /// Sessions before backups existed kept the unsaved text inline. Read only, to move it to a backup.
    var inlineUnsaved: TextFile?

    private enum CodingKeys: String, CodingKey {
        case unsaved, selection, scrollY
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        selection = try container.decode(Int.self, forKey: .selection)
        scrollY = try container.decode(Double.self, forKey: .scrollY)
        if let unsaved = try? container.decodeIfPresent(UnsavedText.self, forKey: .unsaved) {
            self.unsaved = unsaved
        } else {
            inlineUnsaved = try container.decodeIfPresent(TextFile.self, forKey: .unsaved)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(unsaved, forKey: .unsaved)
        try container.encode(selection, forKey: .selection)
        try container.encode(scrollY, forKey: .scrollY)
    }
}

/// Unsaved text of a tab. The text itself is in a backup file, so the session stays small
/// and only tabs that changed are written again.
public struct UnsavedText: Codable, Equatable, Sendable {
    public var backup: UUID
    public var lineEnding: LineEnding
    public var hasBOM: Bool

    public init(backup: UUID, lineEnding: LineEnding = .lf, hasBOM: Bool = false) {
        self.backup = backup
        self.lineEnding = lineEnding
        self.hasBOM = hasBOM
    }

    /// The unsaved text as a file, with `text` read from its backup.
    public func file(text: String) -> TextFile {
        TextFile(text: text, lineEnding: lineEnding, hasBOM: hasBOM)
    }
}

/// Where the session and the backups of unsaved text are kept (port). The app uses `FileSessionStore`.
public protocol SessionStore: Sendable {
    func load() -> Session?
    func save(_ session: Session) throws
    func readBackup(_ id: UUID) -> String?
    func writeBackup(_ id: UUID, text: String) throws
    /// Deletes the backups not in `ids`.
    func removeBackups(except ids: Set<UUID>)
}

/// Stores the session as JSON. A missing or corrupt file loads as nil.
public struct FileSessionStore: SessionStore {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static func applicationSupport() -> FileSessionStore {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Flyder", directoryHint: .isDirectory)
        return FileSessionStore(url: folder.appending(path: "session.json"))
    }

    /// Backups of unsaved text, next to the session file.
    var backups: URL { url.deletingLastPathComponent().appending(path: "backups", directoryHint: .isDirectory) }

    public func load() -> Session? {
        guard let data = try? Data(contentsOf: url),
              var session = try? JSONDecoder().decode(Session.self, from: data) else { return nil }
        // Moves unsaved text kept inline by older versions into backups.
        for (windowIndex, window) in session.windows.enumerated() {
            for (id, state) in window.tabStates {
                guard let inline = state.inlineUnsaved else { continue }
                let backup = UUID()
                guard (try? writeBackup(backup, text: inline.text)) != nil else { continue }
                var migrated = TabSession(selection: state.selection, scrollY: state.scrollY)
                migrated.unsaved = UnsavedText(backup: backup, lineEnding: inline.lineEnding, hasBOM: inline.hasBOM)
                session.windows[windowIndex].tabStates[id] = migrated
            }
        }
        session.moveUnsavedTextToFiles()
        return session
    }

    public func save(_ session: Session) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(session).write(to: url, options: .atomic)
    }

    public func readBackup(_ id: UUID) -> String? {
        try? String(contentsOf: backupURL(id), encoding: .utf8)
    }

    public func writeBackup(_ id: UUID, text: String) throws {
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: backupURL(id), options: .atomic)
    }

    public func removeBackups(except ids: Set<UUID>) {
        let names = Set(ids.map { backupURL($0).lastPathComponent })
        let files = (try? FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)) ?? []
        for file in files where !names.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func backupURL(_ id: UUID) -> URL {
        backups.appending(path: id.uuidString + ".txt")
    }
}
