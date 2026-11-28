import Foundation

public struct Tab: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    /// nil for an untitled tab.
    public var path: String?
    /// A preview tab (italic) is replaced by the next preview. Editing, saving
    /// or double-clicking makes it permanent.
    public var isPreview: Bool

    public init(id: UUID = UUID(), path: String?, isPreview: Bool = false) {
        self.id = id
        self.path = path
        self.isPreview = isPreview
    }
}

public enum TabMove: Sendable {
    case left, right, first, last
}

/// The ordered tabs of one window, which one is active, and recently closed files.
public struct TabList: Codable, Equatable, Sendable {
    public private(set) var tabs: [Tab] = []
    public private(set) var activeID: UUID?
    /// Paths of closed tabs, most recent last, for "Reopen Closed Tab".
    public private(set) var closedPaths: [String] = []

    static let closedLimit = 20

    public init() {}

    public var active: Tab? { tabs.first { $0.id == activeID } }
    public var isEmpty: Bool { tabs.isEmpty }

    public func tab(withPath path: String) -> Tab? {
        tabs.first { $0.path == path }
    }

    /// Opens `path`, or activates its tab if it's already open.
    /// A preview replaces the current preview tab in place.
    @discardableResult
    public mutating func open(path: String, preview: Bool = false) -> Tab {
        if let index = tabs.firstIndex(where: { $0.path == path }) {
            if !preview { tabs[index].isPreview = false }
            activeID = tabs[index].id
            return tabs[index]
        }
        let tab = Tab(path: path, isPreview: preview)
        if preview, let index = tabs.firstIndex(where: \.isPreview) {
            tabs[index] = tab
        } else {
            insertAfterActive(tab)
        }
        activeID = tab.id
        return tab
    }

    @discardableResult
    public mutating func openUntitled() -> Tab {
        let tab = Tab(path: nil)
        insertAfterActive(tab)
        activeID = tab.id
        return tab
    }

    /// Closes the tab and activates its right neighbor (or the left one at the end).
    public mutating func close(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs.remove(at: index)
        if let path = tab.path, !tab.isPreview {
            closedPaths.removeAll { $0 == path }
            closedPaths.append(path)
            if closedPaths.count > Self.closedLimit { closedPaths.removeFirst() }
        }
        if activeID == id {
            activeID = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id
        }
    }

    /// Reopens the most recently closed file that isn't open already.
    public mutating func reopenClosed() -> Tab? {
        while let path = closedPaths.popLast() {
            if tab(withPath: path) == nil { return open(path: path) }
        }
        return nil
    }

    public mutating func promote(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[index].isPreview = false
    }

    /// Updates the path after "Save As" or a rename.
    public mutating func setPath(_ path: String, for id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[index].path = path
        tabs[index].isPreview = false
    }

    public mutating func activate(_ id: UUID) {
        if tabs.contains(where: { $0.id == id }) { activeID = id }
    }

    /// Cmd+1...8 activate that position, Cmd+9 the last tab.
    public mutating func activate(number: Int) {
        guard !tabs.isEmpty, number >= 1 else { return }
        activeID = number == 9 ? tabs[tabs.count - 1].id : (number <= tabs.count ? tabs[number - 1].id : activeID)
    }

    /// Next (+1) or previous (-1) tab, wrapping around.
    public mutating func activate(offset: Int) {
        guard let index = activeIndex else { return }
        activeID = tabs[(index + offset % tabs.count + tabs.count) % tabs.count].id
    }

    public mutating func moveActive(_ move: TabMove) {
        guard let index = activeIndex else { return }
        let target = switch move {
        case .left: max(index - 1, 0)
        case .right: min(index + 1, tabs.count - 1)
        case .first: 0
        case .last: tabs.count - 1
        }
        tabs.insert(tabs.remove(at: index), at: target)
    }

    /// Drag and drop: moves the tab to `index` in the final order.
    public mutating func move(_ id: UUID, to index: Int) {
        guard let from = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: min(max(index, 0), tabs.count))
    }

    private var activeIndex: Int? {
        tabs.firstIndex { $0.id == activeID }
    }

    private mutating func insertAfterActive(_ tab: Tab) {
        tabs.insert(tab, at: activeIndex.map { $0 + 1 } ?? tabs.count)
    }
}
