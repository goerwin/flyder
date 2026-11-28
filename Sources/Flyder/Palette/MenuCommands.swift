import AppKit

/// A command for the palette (F31). The main menu is the single list of commands,
/// so the palette always matches the menus and their shortcuts.
@MainActor
struct MenuCommand {
    /// "Menu: Item", e.g. "File: Save As".
    let title: String
    /// Like "⇧⌘S", or empty.
    let shortcut: String
    let item: NSMenuItem

    func run() {
        guard let action = item.action else { return }
        NSApp.sendAction(action, to: item.target, from: item)
    }
}

@MainActor
enum MenuCommands {
    /// Marks Flyder's own menu items. Items macOS adds (Writing Tools, the window
    /// list) and dynamic ones (Open Recent) aren't commands.
    static let identifier = NSUserInterfaceItemIdentifier("flyder.command")

    /// The commands that are available right now (enabled menu items), in menu order.
    /// Call it while the editor still has focus, so items are validated against it.
    static func available(in menu: NSMenu?, excluding excluded: Set<Selector>) -> [MenuCommand] {
        guard let menu else { return [] }
        return menu.items.flatMap { top in
            top.submenu.map { commands(in: $0, group: top.title, excluding: excluded) } ?? []
        }
    }

    private static func commands(in menu: NSMenu, group: String, excluding excluded: Set<Selector>) -> [MenuCommand] {
        menu.update()
        return menu.items.flatMap { item -> [MenuCommand] in
            if item.isSeparatorItem || item.isHidden || item.isAlternate { return [] }
            if let submenu = item.submenu { return commands(in: submenu, group: item.title, excluding: excluded) }
            guard item.identifier == identifier, let action = item.action, item.isEnabled, !excluded.contains(action) else { return [] }
            var title = item.title
            for suffix in ["...", "…"] where title.hasSuffix(suffix) { title.removeLast(suffix.count) }
            return [MenuCommand(title: "\(group): \(title)", shortcut: shortcut(of: item), item: item)]
        }
    }

    static func shortcut(of item: NSMenuItem) -> String {
        guard let scalar = item.keyEquivalent.unicodeScalars.first else { return "" }
        var modifiers = item.keyEquivalentModifierMask
        let key: String
        switch Int(scalar.value) {
        case NSLeftArrowFunctionKey: key = "←"
        case NSRightArrowFunctionKey: key = "→"
        case NSUpArrowFunctionKey: key = "↑"
        case NSDownArrowFunctionKey: key = "↓"
        case 0x09: key = "⇥"
        case 0x0D: key = "↩"
        case 0x1B: key = "⎋"
        case 0x20: key = "Space"
        default:
            // An uppercase key equivalent means Shift is part of the shortcut.
            if CharacterSet.uppercaseLetters.contains(scalar) { modifiers.insert(.shift) }
            key = item.keyEquivalent.uppercased()
        }
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + key
    }
}
