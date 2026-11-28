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
    }

    /// Captured once, by the names commands had when the menu was built.
    private lazy var defaults: [String: Default] = Dictionary(
        MenuCommands.all(in: NSApp.mainMenu).map {
            ($0.title, Default(item: $0.item, key: $0.item.keyEquivalent, modifiers: $0.item.keyEquivalentModifierMask))
        },
        uniquingKeysWith: { first, _ in first }
    )

    func apply(_ shortcuts: [String: Shortcut?]) {
        for (title, original) in defaults {
            let shortcut = shortcuts[title].map { $0.map { ($0.key, Self.flags($0.modifiers)) } ?? ("", []) }
                ?? (original.key, original.modifiers)
            original.item.keyEquivalent = shortcut.0
            original.item.keyEquivalentModifierMask = shortcut.1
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
