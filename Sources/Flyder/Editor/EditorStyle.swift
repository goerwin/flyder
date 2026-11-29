import AppKit
import FlyderCore
import FlyderEditor

extension EditorTheme {
    /// The editor in Flyder's colors: its accent (which follows the config) and muted text.
    @MainActor static let flyder = EditorTheme(accent: Colors.accent, secondaryText: Colors.secondaryText)
}

extension EditorConfig {
    /// The config file's editor settings (F32), as the editor takes them.
    @MainActor var settings: EditorSettings {
        var settings = EditorSettings()
        settings.fontFamily = fontFamily
        settings.fontSize = fontSize
        settings.wrap = wrap
        settings.tabWidth = tabWidth
        settings.lineNumbers = lineNumbers
        settings.caretColor = caretColor.map(Colors.color)
        settings.caretWidth = caretWidth
        return settings
    }
}
