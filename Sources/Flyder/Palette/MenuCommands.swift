import AppKit
import FlyderCore

/// A command for the palette (F31). The main menu is the single list of commands,
/// so the palette always matches the menus and their shortcuts.
@MainActor
struct MenuCommand {
    /// "Menu: Item", e.g. "File: Save As".
    let title: String
    /// Like "⇧⌘S", or empty.
    let shortcut: String
    let item: NSMenuItem

    /// Listed in the palette (not a key-only command like Copy).
    var isInPalette: Bool { item.identifier == MenuCommands.identifier }

    /// The current shortcut as the config file writes it, or nil.
    var configShortcut: Shortcut? {
        guard let scalar = item.keyEquivalent.unicodeScalars.first else { return nil }
        var modifiers = item.keyEquivalentModifierMask.shortcutModifiers
        // An uppercase key equivalent means Shift is part of the shortcut.
        if CharacterSet.uppercaseLetters.contains(scalar) { modifiers.insert(.shift) }
        return Shortcut(key: item.keyEquivalent.lowercased(), modifiers: modifiers)
    }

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
    /// Flyder's items that aren't listed in the palette (Copy, Minimize...).
    static let keysOnlyIdentifier = NSUserInterfaceItemIdentifier("flyder.command.keysOnly")

    /// The palette's commands that are available right now (enabled menu items), in menu order.
    /// Call it while the editor still has focus, so items are validated against it.
    static func available(in menu: NSMenu?, excluding excluded: Set<Selector>) -> [MenuCommand] {
        guard let menu else { return [] }
        return menu.items.flatMap { top in
            top.submenu.map { commands(in: $0, group: top.title, excluding: excluded, onlyEnabled: true) } ?? []
        }
    }

    /// Every command, enabled or not (to check names in the config file, F32).
    static func all(in menu: NSMenu?) -> [MenuCommand] {
        guard let menu else { return [] }
        return menu.items.flatMap { top in
            top.submenu.map { commands(in: $0, group: top.title, excluding: [], onlyEnabled: false) } ?? []
        }
    }

    private static func commands(in menu: NSMenu, group: String, excluding excluded: Set<Selector>, onlyEnabled: Bool) -> [MenuCommand] {
        if onlyEnabled { menu.update() }
        return menu.items.flatMap { item -> [MenuCommand] in
            if item.isSeparatorItem || item.isAlternate || (onlyEnabled && item.isHidden) { return [] }
            if let submenu = item.submenu { return commands(in: submenu, group: item.title, excluding: excluded, onlyEnabled: onlyEnabled) }
            // The palette (enabled items only) leaves key-only commands out; the config can
            // still change their shortcuts.
            let allowed: Set<NSUserInterfaceItemIdentifier> = onlyEnabled ? [identifier] : [identifier, keysOnlyIdentifier]
            guard let id = item.identifier, allowed.contains(id), let action = item.action, !onlyEnabled || item.isEnabled, !excluded.contains(action) else { return [] }
            var title = item.title
            for suffix in ["...", "…"] where title.hasSuffix(suffix) { title.removeLast(suffix.count) }
            return [MenuCommand(title: "\(group): \(title)", shortcut: shortcut(of: item), item: item)]
        }
    }

    /// The menu item that runs `action`, anywhere in `menu`.
    static func item(for action: Selector, in menu: NSMenu?) -> NSMenuItem? {
        for item in menu?.items ?? [] {
            if item.action == action { return item }
            if let found = Self.item(for: action, in: item.submenu) { return found }
        }
        return nil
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
        case 0x08, 0x7F: key = "⌫"
        case NSF1FunctionKey...NSF35FunctionKey: key = "F\(Int(scalar.value) - NSF1FunctionKey + 1)"
        default:
            // An uppercase key equivalent means Shift is part of the shortcut.
            if CharacterSet.uppercaseLetters.contains(scalar) { modifiers.insert(.shift) }
            key = item.keyEquivalent.uppercased()
        }
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + key
    }
}

extension NSEvent.ModifierFlags {
    /// A menu item's modifiers, from the config file's (F32).
    init(_ modifiers: Set<Shortcut.Modifier>) {
        self = Self.pairs.reduce(into: []) { flags, pair in if modifiers.contains(pair.1) { flags.insert(pair.0) } }
    }

    /// The modifiers as the config file writes them.
    var shortcutModifiers: Set<Shortcut.Modifier> {
        Set(Self.pairs.filter { contains($0.0) }.map(\.1))
    }

    private static let pairs: [(NSEvent.ModifierFlags, Shortcut.Modifier)] = [
        (.command, .command), (.control, .control), (.option, .option), (.shift, .shift)
    ]
}
