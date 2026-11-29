import AppKit

/// `docs/COMMANDS.md`, written by `make docs` from the main menu, the single list of
/// commands (F31). Nothing about commands is written down twice.
@MainActor
enum CommandsDoc {
    static func markdown(_ commands: [MenuCommand]) -> String {
        var lines = [
            "# Commands",
            "",
            "Generated from the app's menus by `make docs`. Don't edit it by hand.",
            "",
            "To change a shortcut, add it to the config file (Cmd+,) by the command's name; `\"\"` removes one:",
            "",
            "```json",
            "\"shortcuts\": { \"Tab: Next Tab\": \"cmd+shift+]\", \"File: New Tab\": \"\" }",
            "```",
            "",
            "Keys: `cmd`, `ctrl`, `alt`, `shift`, plus a character or `up`, `down`, `left`, `right`, `tab`, `enter`, `escape`, `delete`, `space`, `f1`-`f20`.",
            "Commands marked \"not in palette\" are only in the menus (and their shortcuts)."
        ]
        var group = ""
        for command in commands {
            let commandGroup = String(command.title.prefix { $0 != ":" })
            if commandGroup != group {
                group = commandGroup
                lines += ["", "## \(group)", "", "| Command | Shortcut | |", "|---|---|---|"]
            }
            let shortcut = command.configShortcut.map { "`\($0.text)`" } ?? ""
            lines.append("| \(command.title) | \(shortcut.replacingOccurrences(of: "|", with: "\\|")) | \(command.isInPalette ? "" : "not in palette") |")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
