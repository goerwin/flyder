import AppKit
import FlyderCore
import FlyderEditor
import FlyderText

extension EditorTheme {
    /// The editor in Flyder's colors: its accent (which follows the config) and muted text.
    @MainActor static let flyder = EditorTheme(accent: Colors.accent, secondaryText: Colors.secondaryText)
}

extension EditorConfig {
    /// The config file's editor settings (F32), as the editor takes them, scaled by the
    /// window zoom (`Zoom`).
    @MainActor var settings: EditorSettings {
        var settings = EditorSettings()
        settings.fontFamily = fontFamily
        settings.fontSize = fontSize * Zoom.factor
        settings.wrap = wrap
        settings.tabWidth = tabWidth
        settings.lineNumbers = lineNumbers
        settings.caretColor = caretColor.map(Colors.color)
        settings.caretWidth = Zoom.size(caretWidth)
        settings.scale = Zoom.factor
        return settings
    }
}
