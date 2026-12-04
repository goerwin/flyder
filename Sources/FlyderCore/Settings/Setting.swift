import Foundation

/// One `config.json` setting: how it's read and how the README describes it. `Config.settings`
/// is the only list of settings, so the parser, its error messages and the README's table
/// (`make docs`) always agree.
public struct Setting: Sendable {
    public let key: String
    /// The default, as Markdown.
    public let defaultValue: String
    /// What it can be set to, as Markdown.
    public let values: String
    /// What it does, as Markdown.
    public let summary: String
    let read: @Sendable (Any, inout Config) throws(ConfigError) -> Void
}

extension Config {
    public static let fontSizes = 6.0...72.0
    public static let windowZooms = 0.5...3.0

    /// Every setting, in the README's order.
    public static let settings: [Setting] = [
        .text("fontFamily", \.editor.fontFamily, default: "the system's monospaced font", "The editor's font."),
        .number("fontSize", \.editor.fontSize, in: fontSizes, "The editor's font size, in points. Cmd+= and Cmd+- zoom on top of it."),
        .bool("wrap", \.editor.wrap, "Wraps long lines at the window's edge. Option+Z toggles it."),
        .wholeNumber("tabWidth", \.editor.tabWidth, in: 1...16, default: "2 in Markdown, 4 elsewhere",
                     "Spaces per indent, and how wide a tab is drawn. Files that are already indented keep their own."),
        .bool("lineNumbers", \.editor.lineNumbers, "Shows line numbers."),
        .color("caretColor", \.editor.caretColor, default: "the accent", "The caret's color."),
        .number("caretWidth", \.editor.caretWidth, in: 1...8, "The caret's width, in points."),
        .bool("statusBar", \.statusBar, "Shows the line, column and selection size at the bottom of the window."),
        .number("windowZoom", \.windowZoom, in: windowZooms, hint: "1 is 100%", "Scales the whole window: text, rows, bars and spacing. Cmd+Option+= and Cmd+Option+- zoom on top of it."),
        .bool("includeIgnoredFiles", \.includeIgnoredFiles, "Cmd+P and folder search also look in gitignored files."),
        .bool("launchAtLogin", \.launchAtLogin, "Starts Flyder when you log in."),
        .choice("layout", \.appearance.layout,
                "How the sidebar and editor sit in the window: two cards, flush like Cursor, only the editor as a card, or that over an accent glow."),
        .color("accentColor", \.appearance.accent, default: "indigo", "The color of the caret, the tint and the accent details."),
        .number("tint", \.appearance.tint, in: 0...1, "How much the accent colors the window around the editor."),
        .bool("accentDetails", \.appearance.accentDetails, "Uses the accent instead of gray for selected rows, the active tab and sidebar icons."),
        .number("windowOpacity", \.appearance.windowOpacity, in: 0...1, "The window's background: 0 is macOS's frosted glass, 1 is solid."),
        .number("editorOpacity", \.appearance.editorOpacity, in: 0...1,
                "The editor's background: 1 is solid; lower shows the window's glass through it, with less text contrast."),
        Setting(
            key: "shortcuts", defaultValue: "none", values: #"`{ "Command": "keys" }` or `{ "Command": ["keys", "keys"] }`"#,
            summary: #"Changes a command's shortcut; a list gives it several (menus show the first), and `""` or `[]` removes it. A key set here is taken from any command that has it by default; two commands set here can't share one. Command names and keys are in [docs/COMMANDS.md](docs/COMMANDS.md)."#
        ) { value, config throws(ConfigError) in
            guard let shortcuts = value as? [String: Any] else {
                throw ConfigError(message: "\"shortcuts\" must be an object, like { \"Edit: Move Line Up\": \"alt+k\" }.")
            }
            for (command, keys) in shortcuts {
                var list: [Shortcut] = []
                for key in keys as? [Any] ?? [keys] {
                    let text = try string(key, "shortcuts.\(command)")
                    if !text.isEmpty { list.append(try Shortcut(text)) }
                }
                config.shortcuts[command] = list
            }
            // Keys taken from defaults are fine (the config wins), but two of the config's own
            // commands on one key can't both run.
            var owners: [Shortcut: String] = [:]
            for command in config.shortcuts.keys.sorted() {
                for shortcut in Set(config.shortcuts[command] ?? []) {
                    if let other = owners[shortcut] {
                        throw ConfigError(message: "\"\(shortcut.text)\" is set for both \"\(other)\" and \"\(command)\". Give each command its own keys.")
                    }
                    owners[shortcut] = command
                }
            }
        }
    ]

    /// The README's settings table.
    public static var settingsMarkdown: String {
        let rows = settings.map { "| `\($0.key)` | \($0.defaultValue) | \($0.values) | \($0.summary) |" }
        return (["| Setting | Default | Values | What it does |", "| --- | --- | --- | --- |"] + rows).joined(separator: "\n") + "\n"
    }

    static func string(_ value: Any, _ key: String) throws(ConfigError) -> String {
        guard let string = value as? String else { throw ConfigError(message: "\"\(key)\" must be text in quotes.") }
        return string
    }
}

private extension Setting {
    typealias Path<Value> = WritableKeyPath<Config, Value> & Sendable

    static func bool(_ key: String, _ path: Path<Bool>, _ summary: String) -> Setting {
        Setting(key: key, defaultValue: "`\(Config()[keyPath: path])`", values: "`true`, `false`", summary: summary) { value, config throws(ConfigError) in
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
                throw ConfigError(message: "\"\(key)\" must be true or false.")
            }
            config[keyPath: path] = number.boolValue
        }
    }

    /// - Parameter hint: added to the error, like "1 is 100%".
    static func number(_ key: String, _ path: Path<Double>, in range: ClosedRange<Double>, hint: String? = nil, _ summary: String) -> Setting {
        let values = "\(format(range.lowerBound))-\(format(range.upperBound))"
        return Setting(key: key, defaultValue: "`\(format(Config()[keyPath: path]))`", values: values, summary: summary) { value, config throws(ConfigError) in
            let number = try number(value, key)
            guard range.contains(number) else {
                throw ConfigError(message: "\"\(key)\" must be between \(format(range.lowerBound)) and \(format(range.upperBound))\(hint.map { " (\($0))" } ?? "").")
            }
            config[keyPath: path] = number
        }
    }

    static func wholeNumber(_ key: String, _ path: Path<Int?>, in range: ClosedRange<Int>, default: String, _ summary: String) -> Setting {
        Setting(key: key, defaultValue: `default`, values: "\(range.lowerBound)-\(range.upperBound)", summary: summary) { value, config throws(ConfigError) in
            let number = try number(value, key)
            guard number == number.rounded(), range.contains(Int(number)) else {
                throw ConfigError(message: "\"\(key)\" must be a whole number from \(range.lowerBound) to \(range.upperBound).")
            }
            config[keyPath: path] = Int(number)
        }
    }

    static func text(_ key: String, _ path: Path<String?>, default: String, _ summary: String) -> Setting {
        Setting(key: key, defaultValue: `default`, values: "a name, like `\"Menlo\"`", summary: summary) { value, config throws(ConfigError) in
            config[keyPath: path] = try Config.string(value, key)
        }
    }

    static func choice<Choice: RawRepresentable & CaseIterable & SendableMetatype>(_ key: String, _ path: Path<Choice>, _ summary: String) -> Setting
    where Choice.RawValue == String {
        let names = Choice.allCases.map { "\"\($0.rawValue)\"" }
        return Setting(
            key: key, defaultValue: "`\"\(Config()[keyPath: path].rawValue)\"`", values: names.map { "`\($0)`" }.joined(separator: ", "), summary: summary
        ) { value, config throws(ConfigError) in
            guard let choice = Choice(rawValue: try Config.string(value, key)) else {
                throw ConfigError(message: "\"\(key)\" must be one of \(names.joined(separator: ", ")).")
            }
            config[keyPath: path] = choice
        }
    }

    /// "#7c83ff" for both modes, or { "light": "#4f56d9", "dark": "#7c83ff" }.
    static func color(_ key: String, _ path: Path<ThemeColor?>, default: String, _ summary: String) -> Setting {
        let values = ##"`"#7c83ff"`, or `{ "light": "#4f56d9", "dark": "#7c83ff" }`"##
        return Setting(key: key, defaultValue: `default`, values: values, summary: summary) { value, config throws(ConfigError) in
            let message = "\"\(key)\" must be a color like \"#7c83ff\", or { \"light\": \"#4f56d9\", \"dark\": \"#7c83ff\" }."
            if let hex = value as? String {
                guard let color = RGBColor(hex: hex) else { throw ConfigError(message: message) }
                config[keyPath: path] = ThemeColor(light: color, dark: color)
                return
            }
            guard let modes = value as? [String: Any], Set(modes.keys) == ["light", "dark"],
                  let light = (modes["light"] as? String).flatMap(RGBColor.init(hex:)),
                  let dark = (modes["dark"] as? String).flatMap(RGBColor.init(hex:)) else { throw ConfigError(message: message) }
            config[keyPath: path] = ThemeColor(light: light, dark: dark)
        }
    }

    static func number(_ value: Any, _ key: String) throws(ConfigError) -> Double {
        // JSON booleans are NSNumbers too.
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
            throw ConfigError(message: "\"\(key)\" must be a number.")
        }
        return number.doubleValue
    }

    /// 72.0 as "72", 0.5 as "0.5".
    static func format(_ number: Double) -> String { String(format: "%g", number) }
}
