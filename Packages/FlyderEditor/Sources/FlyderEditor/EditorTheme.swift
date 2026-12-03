import AppKit

/// The editor's colors. They adapt to light and dark mode, and text keeps at least WCAG AA
/// contrast (4.5:1) on a dark or white editor background.
@MainActor
public struct EditorTheme {
    /// The caret (unless `EditorSettings.caretColor` is set), list markers and the "#" of
    /// headings. Headings and the text selection are shades of it.
    public let accent: NSColor
    /// Quotes.
    public let secondaryText: NSColor
    /// Selected text: the accent, faint enough to read the text on it.
    let selection: NSColor
    /// Markdown headings (F19): a light shade of the accent (dark) or the accent (light).
    let heading: NSColor

    public init(accent: NSColor = .controlAccentColor, secondaryText: NSColor = .secondaryLabelColor) {
        self.accent = accent
        self.secondaryText = secondaryText
        selection = NSColor(name: nil) { appearance in accent.resolved(for: appearance).withAlphaComponent(0.35) }
        heading = NSColor(name: nil) { appearance in
            let accent = accent.resolved(for: appearance)
            return appearance.isDark ? accent.blended(withFraction: 0.4, of: .white) ?? accent : accent
        }
    }

    /// Markdown markup ("**", "`", link URLs) and line numbers: dimmer than text so the words
    /// stand out, and still 4.5:1 on the editor and on the code band. "Increase contrast"
    /// makes them stronger, like the app's muted text.
    static let markup = NSColor(name: nil) { appearance in
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
        let isHighContrast = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
        let (dark, light): (UInt32, UInt32) = isHighContrast ? (0xB4B4BA, 0x4A4A4F) : (0x8A8A92, 0x6E6E73)
        return shades(dark: dark, light: light).resolved(for: appearance)
    }
    /// Bold Markdown text: full strength, a step above normal text.
    static let strongText = NSColor(name: nil) { $0.isDark ? .white : .black }
    /// Markdown code (F19): warm, and at least 4.5:1 on the window background.
    static let code = NSColor(name: nil) { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 0.98, green: 0.68, blue: 0.48, alpha: 1)
            : NSColor(srgbRed: 0.6, green: 0.22, blue: 0.05, alpha: 1)
    }
    /// Behind inline Markdown code.
    static let inlineCodeBackground = NSColor(name: nil) { ($0.isDark ? NSColor.white : .black).withAlphaComponent(0.07) }
    /// The band behind a Markdown code block. Translucent, so a selection under it shows.
    static let codeBlockBackground = NSColor(name: nil) { ($0.isDark ? NSColor.white : .black).withAlphaComponent(0.045) }
    /// The bar left of a Markdown quote.
    static let quoteBar = NSColor(name: nil) { ($0.isDark ? NSColor.white : .black).withAlphaComponent(0.22) }
    /// Markdown link text (F19).
    static let link = NSColor(name: nil) { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 0.5, green: 0.72, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0, green: 0.35, blue: 0.75, alpha: 1)
    }
    /// Code in Markdown code blocks (F19), like One Dark / One Light. All 4.5:1 on the code band.
    static let codeKeyword = shades(dark: 0xC678DD, light: 0xA626A4)
    static let codeString = shades(dark: 0x98C379, light: 0x3B7A1E)
    static let codeNumber = shades(dark: 0xD19A66, light: 0x985800)
    static let codeComment = shades(dark: 0x8A8A92, light: 0x6E6E73)
    /// JSON keys, so they stand apart from string values.
    static let codeKey = shades(dark: 0xE06C75, light: 0xB8392E)

    private static func shades(dark: UInt32, light: UInt32) -> NSColor {
        func color(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return NSColor(name: nil) { color($0.isDark ? dark : light) }
    }
}

private extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

private extension NSColor {
    /// This dynamic color as it looks in `appearance`.
    func resolved(for appearance: NSAppearance) -> NSColor {
        var color = self
        appearance.performAsCurrentDrawingAppearance { color = self.usingColorSpace(.sRGB) ?? self }
        return color
    }
}
