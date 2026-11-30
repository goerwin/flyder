import Foundation

/// Settings from `~/.config/flyder/config.json` (F32). The file holds only overrides;
/// missing keys keep these defaults.
public struct Config: Equatable, Sendable {
    public var editor = EditorConfig()
    /// Cmd+P and folder search also look in gitignored files (F29).
    public var includeIgnoredFiles = false
    /// Line and column under the editor (F24).
    public var statusBar = true
    /// Scales the whole window: text, rows, bars and spacing (1 = 100%), like Cursor's zoom.
    public var windowZoom = 1.0
    public var launchAtLogin = false
    /// Palette command title ("Edit: Move Line Up") to its shortcut; nil removes it.
    public var shortcuts: [String: Shortcut?] = [:]
    public var appearance = AppearanceConfig()

    public init() {}
}

/// How the window looks: layout, accent and background. None of it is redrawn per frame.
public struct AppearanceConfig: Equatable, Sendable {
    public enum Layout: String, CaseIterable, Sendable {
        /// Sidebar and editor in separate rounded cards (the default).
        case cards
        /// No cards or margins, split by hairlines, like Cursor.
        case flush
        /// The sidebar sits on the window; only the editor is a card.
        case editorCard
        /// Like `editorCard`, over a soft accent glow in the top left.
        case glow
    }

    public var layout = Layout.cards
    /// Nil: Flyder's indigo.
    public var accent: ThemeColor?
    /// How much the accent colors the window around the editor, 0...1.
    public var tint = 0.0
    /// The accent on selected rows, the active tab and folder icons, instead of gray.
    public var accentDetails = false
    /// 0 is macOS's frosted glass; 1 is a solid background.
    public var windowOpacity = 0.0
    /// The editor's background (tab bar and text): 1 is solid; lower lets the window show through.
    public var editorOpacity = 1.0

    public init() {}
}

/// A color for light and dark mode.
public struct ThemeColor: Equatable, Sendable {
    public var light: RGBColor
    public var dark: RGBColor

    public init(light: RGBColor, dark: RGBColor) {
        self.light = light
        self.dark = dark
    }
}

/// An sRGB color, 0...1 per channel.
public struct RGBColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// "#7C83FF" or "7c83ff".
    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

public struct EditorConfig: Equatable, Sendable {
    /// Nil: the system's monospaced font.
    public var fontFamily: String?
    public var fontSize: Double = 15
    public var wrap = true
    /// Spaces per indentation level (and a tab's width). Nil: 2 in Markdown, 4 elsewhere.
    /// Files already indented follow their own indentation.
    public var tabWidth: Int?
    /// Off by default (F24).
    public var lineNumbers = false
    /// Nil: the accent.
    public var caretColor: ThemeColor?
    /// In points.
    public var caretWidth = 2.0

    public init() {}
}

public struct ConfigError: Error, Equatable, LocalizedError {
    public let message: String

    public init(message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

extension Config {
    public static let fontSizes = 6.0...72.0
    public static let tabWidths = 1...16
    public static let caretWidths = 1.0...8.0
    public static let windowZooms = 0.5...3.0

    /// Parses the file. Empty or whitespace-only means all defaults.
    public static func parse(_ data: Data) throws(ConfigError) -> Config {
        var config = Config()
        guard !String(decoding: data, as: UTF8.self).allSatisfy(\.isWhitespace) else { return config }
        let json: Any
        do {
            json = try JSONSerialization.jsonObject(with: data)
        } catch {
            let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String
            throw ConfigError(message: "It isn't valid JSON" + (detail.map { ": \($0)" } ?? "."))
        }
        guard let settings = json as? [String: Any] else { throw ConfigError(message: "It must be a JSON object: { ... }.") }

        for (key, value) in settings {
            switch key {
            case "fontFamily":
                config.editor.fontFamily = try string(value, key)
            case "fontSize":
                let size = try number(value, key)
                guard fontSizes.contains(size) else { throw ConfigError(message: "\"fontSize\" must be between 6 and 72.") }
                config.editor.fontSize = size
            case "wrap":
                config.editor.wrap = try bool(value, key)
            case "lineNumbers":
                config.editor.lineNumbers = try bool(value, key)
            case "caretColor":
                config.editor.caretColor = try themeColor(value, key)
            case "caretWidth":
                let width = try number(value, key)
                guard caretWidths.contains(width) else { throw ConfigError(message: "\"caretWidth\" must be between 1 and 8.") }
                config.editor.caretWidth = width
            case "tabWidth":
                let width = try number(value, key)
                guard width == width.rounded(), tabWidths.contains(Int(width)) else {
                    throw ConfigError(message: "\"tabWidth\" must be a whole number from 1 to 16.")
                }
                config.editor.tabWidth = Int(width)
            case "includeIgnoredFiles":
                config.includeIgnoredFiles = try bool(value, key)
            case "statusBar":
                config.statusBar = try bool(value, key)
            case "windowZoom":
                let zoom = try number(value, key)
                guard windowZooms.contains(zoom) else { throw ConfigError(message: "\"windowZoom\" must be between 0.5 and 3 (1 is 100%).") }
                config.windowZoom = zoom
            case "launchAtLogin":
                config.launchAtLogin = try bool(value, key)
            case "layout":
                let name = try string(value, key)
                guard let layout = AppearanceConfig.Layout(rawValue: name) else {
                    let names = AppearanceConfig.Layout.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")
                    throw ConfigError(message: "\"layout\" must be one of \(names).")
                }
                config.appearance.layout = layout
            case "accentColor":
                config.appearance.accent = try themeColor(value, key)
            case "tint":
                config.appearance.tint = try fraction(value, key)
            case "accentDetails":
                config.appearance.accentDetails = try bool(value, key)
            case "windowOpacity":
                config.appearance.windowOpacity = try fraction(value, key)
            case "editorOpacity":
                config.appearance.editorOpacity = try fraction(value, key)
            case "shortcuts":
                guard let shortcuts = value as? [String: Any] else {
                    throw ConfigError(message: "\"shortcuts\" must be an object, like { \"Edit: Move Line Up\": \"alt+k\" }.")
                }
                for (command, keys) in shortcuts {
                    let text = try string(keys, "shortcuts.\(command)")
                    config.shortcuts[command] = text.isEmpty ? .some(nil) : try Shortcut(text)
                }
            default:
                throw ConfigError(message: "Unknown setting \"\(key)\".")
            }
        }
        return config
    }

    private static func string(_ value: Any, _ key: String) throws(ConfigError) -> String {
        guard let string = value as? String else { throw ConfigError(message: "\"\(key)\" must be text in quotes.") }
        return string
    }

    private static func number(_ value: Any, _ key: String) throws(ConfigError) -> Double {
        // JSON booleans are NSNumbers too.
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
            throw ConfigError(message: "\"\(key)\" must be a number.")
        }
        return number.doubleValue
    }

    private static func fraction(_ value: Any, _ key: String) throws(ConfigError) -> Double {
        let number = try number(value, key)
        guard (0...1).contains(number) else { throw ConfigError(message: "\"\(key)\" must be between 0 and 1.") }
        return number
    }

    /// "#7c83ff" for both modes, or { "light": "#4f56d9", "dark": "#7c83ff" }.
    private static func themeColor(_ value: Any, _ key: String) throws(ConfigError) -> ThemeColor {
        let message = "\"\(key)\" must be a color like \"#7c83ff\", or { \"light\": \"#4f56d9\", \"dark\": \"#7c83ff\" }."
        if let hex = value as? String {
            guard let color = RGBColor(hex: hex) else { throw ConfigError(message: message) }
            return ThemeColor(light: color, dark: color)
        }
        guard let modes = value as? [String: Any], Set(modes.keys) == ["light", "dark"],
              let light = (modes["light"] as? String).flatMap(RGBColor.init(hex:)),
              let dark = (modes["dark"] as? String).flatMap(RGBColor.init(hex:)) else { throw ConfigError(message: message) }
        return ThemeColor(light: light, dark: dark)
    }

    private static func bool(_ value: Any, _ key: String) throws(ConfigError) -> Bool {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
            throw ConfigError(message: "\"\(key)\" must be true or false.")
        }
        return number.boolValue
    }
}

/// A keyboard shortcut written like "cmd+shift+p" or "alt+up" (F32).
public struct Shortcut: Equatable, Sendable {
    public enum Modifier: String, CaseIterable, Sendable {
        case command, control, option, shift
    }

    /// The menu key equivalent: a lowercase character, or a special key's character.
    public let key: String
    public let modifiers: Set<Modifier>

    static let modifierNames: [String: Modifier] = [
        "cmd": .command, "command": .command, "ctrl": .control, "control": .control,
        "alt": .option, "opt": .option, "option": .option, "shift": .shift
    ]
    /// AppKit's function-key characters (NSUpArrowFunctionKey...), and plain control characters.
    static let namedKeys: [String: String] = [
        "up": "\u{F700}", "down": "\u{F701}", "left": "\u{F702}", "right": "\u{F703}",
        "tab": "\t", "enter": "\r", "return": "\r", "escape": "\u{1B}", "esc": "\u{1B}",
        "delete": "\u{8}", "backspace": "\u{8}", "space": " "
    ]

    public init(key: String, modifiers: Set<Modifier>) {
        self.key = key
        self.modifiers = modifiers
    }

    /// As written in the config file, like "cmd+shift+p" (`init(_:)` reads it back).
    public var text: String {
        let order: [(Modifier, String)] = [(.command, "cmd"), (.control, "ctrl"), (.option, "alt"), (.shift, "shift")]
        let keyName = Self.keyNames[key] ?? Self.functionKeyName(key) ?? key
        return (order.filter { modifiers.contains($0.0) }.map(\.1) + [keyName]).joined(separator: "+")
    }

    /// The names `text` uses for special keys (one per key).
    static let keyNames: [String: String] = [
        "\u{F700}": "up", "\u{F701}": "down", "\u{F702}": "left", "\u{F703}": "right", "\t": "tab", "\r": "enter",
        "\u{1B}": "escape", "\u{8}": "delete", " ": "space"
    ]
    /// AppKit's F1 key (NSF1FunctionKey); F2... follow it.
    private static let f1: UInt32 = 0xF704

    /// "f1"..."f20".
    private static func functionKey(_ name: String) -> String? {
        guard name.hasPrefix("f"), let number = UInt32(name.dropFirst()), (1...20).contains(number) else { return nil }
        return UnicodeScalar(f1 + number - 1).map { String(Character($0)) }
    }

    private static func functionKeyName(_ key: String) -> String? {
        guard let scalar = key.unicodeScalars.first, key.unicodeScalars.count == 1, (f1..<f1 + 20).contains(scalar.value) else { return nil }
        return "f\(scalar.value - f1 + 1)"
    }

    public init(_ text: String) throws(ConfigError) {
        let parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        // "cmd++" means Cmd and the plus key.
        var names = parts
        if text.hasSuffix("++") { names = Array(parts.dropLast(2)) + ["+"] }
        guard let keyName = names.last, !keyName.isEmpty else { throw Self.invalid(text) }
        var modifiers: Set<Modifier> = []
        for name in names.dropLast() {
            guard let modifier = Self.modifierNames[name] else { throw Self.invalid(text) }
            modifiers.insert(modifier)
        }
        if let named = Self.namedKeys[keyName] {
            key = named
        } else if let function = Self.functionKey(keyName) {
            key = function
        } else if keyName.count == 1 {
            key = keyName
        } else {
            throw Self.invalid(text)
        }
        self.modifiers = modifiers
    }

    private static func invalid(_ text: String) -> ConfigError {
        ConfigError(message: "\"\(text)\" isn't a shortcut. Write it like \"cmd+shift+p\", \"alt+k\" or \"ctrl+up\".")
    }
}
