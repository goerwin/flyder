import AppKit

/// Menu bar icon showing Flyder is running, also while hidden (F4).
@MainActor
final class MenuBarItem {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let recentMenu: RecentMenu

    /// The caret icon from the app bundle, tinted by macOS like a symbol.
    private static var icon: NSImage? {
        let image = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
            ?? NSImage(systemSymbolName: "text.page", accessibilityDescription: nil)
        image?.isTemplate = true
        image?.accessibilityDescription = "Flyder"
        return image
    }

    init(delegate: AppDelegate) {
        recentMenu = RecentMenu(delegate: delegate)
        item.button?.image = Self.icon
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Show Flyder", action: #selector(AppDelegate.showFlyder(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "New Window", action: #selector(AppDelegate.newWindow(_:)), keyEquivalent: ""))
        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        recent.submenu = recentMenu.menu
        menu.addItem(recent)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Check for Updates...", action: #selector(AppDelegate.checkForUpdates(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Quit Flyder Completely", action: #selector(AppDelegate.quitCompletely(_:)), keyEquivalent: ""))
        menu.items.forEach { $0.target = delegate }
        item.menu = menu
    }
}

/// An "Open Recent" submenu filled from the recent items each time it opens (F12).
@MainActor
final class RecentMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu(title: "Open Recent")
    private weak var delegate: AppDelegate?

    init(delegate: AppDelegate?) {
        self.delegate = delegate
        super.init()
        menu.delegate = self
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let paths = (delegate?.recents.paths ?? []).filter { FileManager.default.fileExists(atPath: $0) }
        if paths.isEmpty {
            menu.addItem(NSMenuItem(title: "No Recent Items", action: nil, keyEquivalent: ""))
            return
        }
        for path in paths {
            let item = NSMenuItem(title: (path as NSString).lastPathComponent, action: #selector(AppDelegate.openRecent(_:)), keyEquivalent: "")
            item.target = delegate
            item.representedObject = path
            item.toolTip = path
            item.image = NSWorkspace.shared.icon(forFile: path)
            item.image?.size = NSSize(width: 16, height: 16)
            menu.addItem(item)
        }
    }
}
