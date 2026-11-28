import Foundation

/// Everything needed to bring Flyder back exactly as it was (F2, F3).
public struct Session: Codable, Equatable, Sendable {
    public var windows: [WindowSession]
    public var recents: RecentItems

    public init(windows: [WindowSession] = [], recents: RecentItems = RecentItems()) {
        self.windows = windows
        self.recents = recents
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

    public init(
        id: UUID = UUID(), folder: String? = nil, frame: [Double]? = nil, tabs: TabList = TabList(),
        tabStates: [UUID: TabSession] = [:], sidebar: SidebarSession? = nil
    ) {
        self.id = id
        self.folder = folder
        self.frame = frame
        self.tabs = tabs
        self.tabStates = tabStates
        self.sidebar = sidebar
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
    public var unsaved: TextFile?
    public var selection: Int
    public var scrollY: Double

    public init(unsaved: TextFile? = nil, selection: Int = 0, scrollY: Double = 0) {
        self.unsaved = unsaved
        self.selection = selection
        self.scrollY = scrollY
    }
}

/// Where the session is kept (port). The app uses `FileSessionStore`.
public protocol SessionStore: Sendable {
    func load() -> Session?
    func save(_ session: Session) throws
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

    public func load() -> Session? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    public func save(_ session: Session) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(session).write(to: url, options: .atomic)
    }
}
