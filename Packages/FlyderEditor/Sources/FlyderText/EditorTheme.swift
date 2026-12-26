import Foundation

/// The editor's colors. They adapt to light and dark mode, and text keeps at least WCAG AA
/// contrast (4.5:1) on a dark or white editor background.
@MainActor
public struct EditorTheme {
    /// The caret (unless `EditorSettings.caretColor` is set), list markers and the "#" of
    /// headings. Headings and the text selection are shades of it.
    public let accent: PlatformColor
    /// Quotes.
    public let secondaryText: PlatformColor
    /// Selected text: the accent, faint enough to read the text on it.
    public let selection: PlatformColor
    /// Search matches: fainter than the selection...
    public let match: PlatformColor
    /// ...and the current one stronger, so it's easy to find among them.
    public let currentMatch: PlatformColor
    /// Markdown headings (F19): a light shade of the accent (dark) or the accent (light).
    public let heading: PlatformColor

    public init(accent: PlatformColor = .systemAccent, secondaryText: PlatformColor = .systemSecondaryText) {
        self.accent = accent
        self.secondaryText = secondaryText
        selection = .dynamic { $0.resolve(accent).withAlphaComponent(0.35) }
        match = .dynamic { $0.resolve(accent).withAlphaComponent(0.22) }
        currentMatch = .dynamic { $0.resolve(accent).withAlphaComponent($0.isDark ? 0.65 : 0.5) }
        heading = .dynamic { context in
            let accent = context.resolve(accent)
            return context.isDark ? accent.blended(0.4, of: .white) : accent
        }
    }

    /// Markdown markup ("**", "`", link URLs) and line numbers: dimmer than text so the words
    /// stand out, and still 4.5:1 on the editor and on the code band. "Increase contrast"
    /// makes them stronger, like the app's muted text.
    public static let markup = PlatformColor.dynamic { context in
        let (dark, light): (UInt32, UInt32) = context.isHighContrast ? (0xB4B4BA, 0x4A4A4F) : (0x8A8A92, 0x6E6E73)
        return .srgb(context.isDark ? dark : light)
    }
    /// Bold Markdown text: full strength, a step above normal text.
    static let strongText = PlatformColor.dynamic { $0.isDark ? .white : .black }
    /// Markdown code (F19): warm, and at least 4.5:1 on the window background.
    static let code = PlatformColor.dynamic { $0.isDark ? .srgb(0.98, 0.68, 0.48) : .srgb(0.6, 0.22, 0.05) }
    /// Behind inline Markdown code.
    static let inlineCodeBackground = PlatformColor.dynamic { ($0.isDark ? PlatformColor.white : .black).withAlphaComponent(0.07) }
    /// The band behind a Markdown code block. Translucent, so a selection under it shows.
    public static let codeBlockBackground = PlatformColor.dynamic { ($0.isDark ? PlatformColor.white : .black).withAlphaComponent(0.045) }
    /// The bar left of a Markdown quote.
    public static let quoteBar = PlatformColor.dynamic { ($0.isDark ? PlatformColor.white : .black).withAlphaComponent(0.22) }
    /// Markdown link text (F19).
    static let link = PlatformColor.dynamic { $0.isDark ? .srgb(0.5, 0.72, 1) : .srgb(0, 0.35, 0.75) }
    /// Code in Markdown code blocks (F19), like One Dark / One Light. All 4.5:1 on the code band.
    static let codeKeyword = shades(dark: 0xC678DD, light: 0xA626A4)
    static let codeString = shades(dark: 0x98C379, light: 0x3B7A1E)
    static let codeNumber = shades(dark: 0xD19A66, light: 0x985800)
    static let codeComment = shades(dark: 0x8A8A92, light: 0x6E6E73)
    /// JSON keys, so they stand apart from string values.
    static let codeKey = shades(dark: 0xE06C75, light: 0xB8392E)

    private static func shades(dark: UInt32, light: UInt32) -> PlatformColor {
        .dynamic { .srgb($0.isDark ? dark : light) }
    }
}
