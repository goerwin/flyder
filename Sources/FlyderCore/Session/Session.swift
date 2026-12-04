import Foundation

/// Everything needed to bring Flyder back exactly as it was (F2, F3).
public struct Session: Codable, Equatable, Sendable {
    public var windows: [WindowSession]
    public var recents: RecentItems
    public var view: ViewState
    /// Unsaved text of files, by path. It outlives the file's tab and window: opening the
    /// file again, in any window, brings it back. Untitled tabs keep theirs in `tabStates`.
    public var unsavedFiles: [String: UnsavedText]

    public init(
        windows: [WindowSession] = [], recents: RecentItems = RecentItems(), view: ViewState = ViewState(),
        unsavedFiles: [String: UnsavedText] = [:]
    ) {
        self.windows = windows
        self.recents = recents
        self.view = view
        self.unsavedFiles = unsavedFiles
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
}

/// Font and window zoom and the word wrap toggle (F24), for all windows, on top of the config file.
public struct ViewState: Codable, Equatable, Sendable {
    /// Points added to the config's font size (Cmd+= / Cmd+-).
    public var fontZoom: Double
    /// Option+Z. Nil: the config's `wrap`.
    public var wrap: Bool?
    /// Added to the config's `windowZoom` (Cmd+Option+= / Cmd+Option+-). Nil: nothing added.
    public var windowZoom: Double?

    public init(fontZoom: Double = 0, wrap: Bool? = nil, windowZoom: Double? = nil) {
        self.fontZoom = fontZoom
        self.wrap = wrap
        self.windowZoom = windowZoom
    }

    /// The window zoom to use with the config's `windowZoom`, within the allowed range.
    public func windowZoom(base: Double) -> Double {
        min(max(base + (windowZoom ?? 0), Config.windowZooms.lowerBound), Config.windowZooms.upperBound)
    }

    /// Zooms the window by `step` (0.1 is 10%), but not past the allowed range.
    public mutating func zoomWindow(by step: Double, base: Double) {
        // Rounded, so ten 0.1 steps add up to exactly 1.
        let zoom = ((windowZoom(base: base) + step) * 100).rounded() / 100
        let added = min(max(zoom, Config.windowZooms.lowerBound), Config.windowZooms.upperBound) - base
        windowZoom = added == 0 ? nil : added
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
    /// Nil for windows without a folder.
    public var sidebar: SidebarSession?
    /// Files shown in the window, most recent first, for Cmd+P.
    public var recentPaths: [String]

    public init(
        id: UUID = UUID(), folder: String? = nil, frame: [Double]? = nil, tabs: TabList = TabList(),
        tabStates: [UUID: TabSession] = [:], sidebar: SidebarSession? = nil, recentPaths: [String] = []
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
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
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
