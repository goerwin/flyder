import AppKit
import FlyderCore

/// Applies the config file's shortcuts to the main menu (F32). The menu is the single
/// list of commands, so the palette and the menus show the new shortcuts too.
@MainActor
final class ShortcutOverrides {
    private struct Default {
        let item: NSMenuItem
        let key: String
        let modifiers: NSEvent.ModifierFlags
        /// The same keys as the config writes them, to see if the config took them.
        let shortcut: Shortcut?
    }

    /// Captured once, by the names commands had when the menu was built.
    private lazy var defaults: [String: Default] = Dictionary(
        MenuCommands.all(in: NSApp.mainMenu).map {
            ($0.title, Default(item: $0.item, key: $0.item.keyEquivalent, modifiers: $0.item.keyEquivalentModifierMask, shortcut: $0.configShortcut))
        },
        uniquingKeysWith: { first, _ in first }
    )

    /// Hidden copies of menu items that answer a command's extra shortcuts.
    private var extras: [NSMenuItem] = []

    func apply(_ shortcuts: [String: [Shortcut]]) {
        for extra in extras { extra.menu?.removeItem(extra) }
        extras = []
        // A key the config gives to a command is taken from any command that has it by default.
        let taken = Set(shortcuts.values.joined())
        for (title, original) in defaults {
            let unchanged = original.shortcut.map(taken.contains) == true ? [] : [(original.key, original.modifiers)]
            let keys = shortcuts[title].map { $0.map { ($0.key, Self.flags($0.modifiers)) } } ?? unchanged
            original.item.keyEquivalent = keys.first?.0 ?? ""
            original.item.keyEquivalentModifierMask = keys.first?.1 ?? []
            guard let menu = original.item.menu else { continue }
            for (offset, (key, modifiers)) in keys.dropFirst().enumerated() {
                // A copy keeps the action, target and tag. Hidden items still answer their shortcut
                // (the palette skips them); without the command identifier, nothing lists them as commands.
                guard let extra = original.item.copy() as? NSMenuItem else { continue }
                extra.identifier = nil
                extra.keyEquivalent = key
                extra.keyEquivalentModifierMask = modifiers
                extra.isHidden = true
                extra.allowsKeyEquivalentWhenHidden = true
                menu.insertItem(extra, at: menu.index(of: original.item) + 1 + offset)
                extras.append(extra)
            }
        }
    }

    private static func flags(_ modifiers: Set<Shortcut.Modifier>) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        return flags
    }
}
