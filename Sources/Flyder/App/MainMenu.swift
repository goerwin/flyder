import AppKit
import FlyderEditor

@MainActor
enum MainMenu {
    /// Kept alive here: NSMenu holds its delegate weakly.
    private static var recentMenu: RecentMenu?

    static func make(delegate: AppDelegate) -> NSMenu {
        let recentMenu = RecentMenu(delegate: delegate)
        Self.recentMenu = recentMenu
        let openRecent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        openRecent.submenu = recentMenu.menu

        let menu = NSMenu()
        menu.addSubmenu("Flyder", [
            keysOnly(item("About Flyder", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))),
            item("Check for Updates...", #selector(AppDelegate.checkForUpdates(_:))),
            .separator(),
            item("Settings...", #selector(AppDelegate.openSettings(_:)), ","),
            .separator(),
            keysOnly(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])),
            keysOnly(item("Show All", #selector(NSApplication.unhideAllApplications(_:)))),
            .separator(),
            // Cmd+Q hides Flyder and keeps it running, so the next open is instant (F4).
            item("Quit Flyder", #selector(AppDelegate.hideFlyder(_:)), "q"),
            item("Quit Flyder Completely", #selector(AppDelegate.quitCompletely(_:)), "q", [.command, .option])
        ])
        menu.addSubmenu("File", [
            item("New Window", #selector(AppDelegate.newWindow(_:)), "n"),
            item("New Tab", #selector(AppDelegate.newTab(_:)), "t"),
            item("New File...", #selector(WorkspaceWindowController.newFileInFolder(_:)), "n", [.command, .option]),
            item("Open...", #selector(AppDelegate.openDocument(_:)), "o"),
            item("Go to File...", #selector(WorkspaceWindowController.goToFile(_:)), "p"),
            openRecent,
            item("Reopen Closed Tab", #selector(WorkspaceWindowController.reopenClosedTab(_:)), "t", [.command, .shift]),
            .separator(),
            item("Close Tab", #selector(WorkspaceWindowController.closeTab(_:) as (WorkspaceWindowController) -> (Any?) -> Void), "w"),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w", [.command, .shift]),
            item("Save", #selector(WorkspaceWindowController.saveDocument(_:)), "s"),
            item("Save As...", #selector(WorkspaceWindowController.saveDocumentAs(_:)), "s", [.command, .shift]),
            .separator(),
            item("Reveal in Finder", #selector(WorkspaceWindowController.revealActiveFileInFinder(_:)), "r", [.command, .option]),
            item("Copy Path", #selector(WorkspaceWindowController.copyActivePath(_:)), "c", [.command, .option]),
            item("Copy Relative Path", #selector(WorkspaceWindowController.copyActiveRelativePath(_:)), "c", [.command, .option, .shift]),
            .separator(),
            item("Rename File...", #selector(WorkspaceWindowController.renameActiveFile(_:)), String(UnicodeScalar(NSF2FunctionKey)!), []),
            item("Move File...", #selector(WorkspaceWindowController.moveActiveFile(_:))),
            item("Delete File", #selector(WorkspaceWindowController.trashActiveFile(_:))),
            .separator(),
            item("Show File History...", #selector(WorkspaceWindowController.showFileHistory(_:))),
            item("Restore Deleted File...", #selector(WorkspaceWindowController.restoreDeletedFile(_:)))
        ])
        menu.addSubmenu("Edit", [
            keysOnly(item("Undo", Selector(("undo:")), "z")),
            keysOnly(item("Redo", Selector(("redo:")), "z", [.command, .shift])),
            .separator(),
            keysOnly(item("Cut", #selector(NSText.cut(_:)), "x")),
            keysOnly(item("Copy", #selector(NSText.copy(_:)), "c")),
            keysOnly(item("Paste", #selector(NSText.paste(_:)), "v")),
            keysOnly(item("Select All", #selector(NSText.selectAll(_:)), "a")),
            .separator(),
            item("Move Line Up", #selector(EditorActions.moveLineUp(_:)), "k", .option),
            item("Move Line Down", #selector(EditorActions.moveLineDown(_:)), "j", .option),
            item("Copy Line Up", #selector(EditorActions.copyLineUp(_:)), arrow(NSUpArrowFunctionKey), [.option, .shift]),
            item("Copy Line Down", #selector(EditorActions.copyLineDown(_:)), arrow(NSDownArrowFunctionKey), [.option, .shift]),
            keysOnly(item("Delete Line", #selector(EditorActions.deleteLine(_:)), "k", [.command, .shift])),
            item("Select Line", #selector(NSResponder.selectLine(_:)), "l"),
            item("Cursor Undo", #selector(EditorActions.cursorUndo(_:)), "u"),
            item("Cursor Redo", #selector(EditorActions.cursorRedo(_:)), "u", [.command, .shift]),
            item("Swap Selection Ends", #selector(EditorActions.swapSelectionEnds(_:)), ";", .option),
            item("Insert Line Below", #selector(EditorActions.insertLineBelow(_:)), "\r"),
            item("Insert Line Above", #selector(EditorActions.insertLineAbove(_:)), "\r", [.command, .shift]),
            item("Indent Lines", #selector(EditorActions.indentLines(_:)), "]"),
            item("Outdent Lines", #selector(EditorActions.outdentLines(_:)), "["),
            .separator(),
            submenu("Find", [
                findItem("Find...", .showFindInterface, "f"),
                findItem("Replace...", .showReplaceInterface, "f", [.command, .option]),
                findItem("Find Next", .nextMatch, "g"),
                findItem("Find Previous", .previousMatch, "g", [.command, .shift]),
                findItem("Use Selection for Find", .setSearchString, ""),
                .separator(),
                item("Find in Folder...", #selector(WorkspaceWindowController.findInFolder(_:)), "f", [.command, .shift])
            ])
        ])
        menu.addSubmenu("View", [
            item("Command Palette...", #selector(WorkspaceWindowController.showCommandPalette(_:)), "p", [.command, .shift]),
            item("Hide Sidebar", #selector(WorkspaceWindowController.toggleFolderSidebar(_:)), "b"),
            item("Focus Sidebar", #selector(WorkspaceWindowController.focusSidebar(_:)), "e", [.command, .shift]),
            item("Focus Editor", #selector(WorkspaceWindowController.focusEditor(_:)), "e"),
            .separator(),
            item("Zoom In", #selector(AppDelegate.zoomIn(_:)), "="),
            item("Zoom Out", #selector(AppDelegate.zoomOut(_:)), "-"),
            item("Reset Zoom", #selector(AppDelegate.resetZoom(_:)), "0"),
            item("Zoom Window In", #selector(AppDelegate.zoomWindowIn(_:)), "=", [.command, .option]),
            item("Zoom Window Out", #selector(AppDelegate.zoomWindowOut(_:)), "-", [.command, .option]),
            item("Reset Window Zoom", #selector(AppDelegate.resetWindowZoom(_:)), "0", [.command, .option]),
            item("Word Wrap", #selector(AppDelegate.toggleWordWrap(_:)), "z", [.option])
        ])
        menu.addSubmenu("Tab", [
            item("Next Tab", #selector(WorkspaceWindowController.selectNextTab(_:)), "\t", [.control]),
            item("Previous Tab", #selector(WorkspaceWindowController.selectPreviousTab(_:)), "\t", [.control, .shift]),
            .separator(),
            item("Move Tab Left", #selector(WorkspaceWindowController.moveTabLeft(_:)), arrow(NSLeftArrowFunctionKey), [.command, .option, .shift]),
            item("Move Tab Right", #selector(WorkspaceWindowController.moveTabRight(_:)), arrow(NSRightArrowFunctionKey), [.command, .option, .shift]),
            item("Move Tab to First", #selector(WorkspaceWindowController.moveTabToFirst(_:))),
            item("Move Tab to Last", #selector(WorkspaceWindowController.moveTabToLast(_:))),
            .separator()
        ] + (1...9).map(tabNumberItem))
        let window = menu.addSubmenu("Window", [
            keysOnly(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")),
            keysOnly(item("Zoom", #selector(NSWindow.performZoom(_:)))),
            .separator(),
            keysOnly(item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))))
        ])
        NSApp.windowsMenu = window
        return menu
    }

    private static func arrow(_ key: Int) -> String {
        String(Character(UnicodeScalar(UInt16(key))!))
    }

    /// Cmd+1...9 (Cmd+9 is the last tab). Key-only: nine palette rows nobody would pick.
    private static func tabNumberItem(_ number: Int) -> NSMenuItem {
        let item = keysOnly(item(number == 9 ? "Last Tab" : "Tab \(number)", #selector(WorkspaceWindowController.selectTabByNumber(_:)), "\(number)"))
        item.tag = number
        return item
    }

    /// A command used by its shortcut, left out of the palette to keep it short (F31). Its
    /// shortcut can still be changed in the config file.
    private static func keysOnly(_ item: NSMenuItem) -> NSMenuItem {
        item.identifier = MenuCommands.keysOnlyIdentifier
        return item
    }

    private static func item(
        _ title: String,
        _ action: Selector,
        _ key: String = "",
        _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        // Flyder's own items are the commands in the palette (F31).
        item.identifier = MenuCommands.identifier
        return item
    }

    private static func findItem(
        _ title: String,
        _ action: NSTextFinder.Action,
        _ key: String,
        _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = item(title, #selector(NSTextView.performTextFinderAction(_:)), key, modifiers)
        item.tag = action.rawValue
        return item
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = NSMenu(title: title)
        items.forEach(item.submenu!.addItem)
        return item
    }
}

private extension NSMenu {
    @discardableResult
    func addSubmenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        parent.submenu = menu
        addItem(parent)
        return menu
    }
}
