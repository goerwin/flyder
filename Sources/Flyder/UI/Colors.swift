import AppKit
import FlyderCore

/// Shared colors. They adapt to light/dark mode and to "Increase contrast", and text
/// colors keep at least WCAG AA contrast (4.5:1) on the translucent window background.
@MainActor
enum Colors {
    /// The appearance settings (F32) the colors follow. Views redraw when it changes
    /// (`NSView.redrawForAppearanceChange`).
    static var appearance = AppearanceConfig()

    /// Flyder's accent (the caret in the app icon, Resources/Icon/AppIcon.svg): indigo,
    /// unless the config sets one. Light mode uses a darker shade so it keeps 4.5:1 on white.
    static let accent = NSColor(name: "FlyderAccent") { appearance in
        if let custom = Colors.appearance.accent { return color(custom).resolved(for: appearance) }
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return isDark
            ? NSColor(srgbRed: 0x7C / 255, green: 0x83 / 255, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0x4F / 255, green: 0x56 / 255, blue: 0xD9 / 255, alpha: 1)
    }

    /// A color from the settings, for light and dark mode.
    static func color(_ theme: ThemeColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let color = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? theme.dark : theme.light
            return NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
        }
    }

    /// Selected text in the editor: the accent, faint enough to read the text on it.
    static let textSelection = NSColor(name: "FlyderTextSelection") { appearance in
        accent.resolved(for: appearance).withAlphaComponent(0.35)
    }

    /// Muted text and icons (inactive tabs, folder paths, the title).
    /// The system's `secondaryLabelColor` drops to about 2.3:1 over our translucent
    /// background, so this one is a bit stronger.
    static let secondaryText = NSColor(name: "FlyderSecondaryText") { appearance in
        switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
        case .darkAqua: NSColor.white.withAlphaComponent(0.68)
        case .accessibilityHighContrastAqua: NSColor.black.withAlphaComponent(0.85)
        case .accessibilityHighContrastDarkAqua: NSColor.white.withAlphaComponent(0.85)
        default: NSColor.black.withAlphaComponent(0.7)
        }
    }

    /// Background of selected rows. Selection is shown by background only, never by font
    /// weight or borders, so nothing changes size.
    static let selection = NSColor(name: "FlyderSelection") { appearance in
        let isHighContrast = appearance.name.rawValue.contains("HighContrast")
        if Colors.appearance.accentDetails {
            return accent.resolved(for: appearance).withAlphaComponent(isHighContrast ? 0.4 : 0.26)
        }
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return (isDark ? NSColor.white : NSColor.black).withAlphaComponent(isHighContrast ? 0.22 : 0.1)
    }

    /// `selection` in a list without the keyboard: neutral gray, even with accent details.
    static let inactiveSelection = NSColor(name: "FlyderInactiveSelection") { appearance in
        let isHighContrast = appearance.name.rawValue.contains("HighContrast")
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return (isDark ? NSColor.white : NSColor.black).withAlphaComponent(isHighContrast ? 0.14 : 0.055)
    }

    /// Background of the active tab: like `selection`, fainter with accent details.
    static let activeTab = NSColor(name: "FlyderActiveTab") { appearance in
        guard Colors.appearance.accentDetails else { return selection.resolved(for: appearance) }
        let isHighContrast = appearance.name.rawValue.contains("HighContrast")
        return accent.resolved(for: appearance).withAlphaComponent(isHighContrast ? 0.3 : 0.16)
    }

    /// Sidebar icons: muted, or the accent with accent details.
    static let folderIcon = NSColor(name: "FlyderFolderIcon") { appearance in
        (Colors.appearance.accentDetails ? accent : secondaryText).resolved(for: appearance)
    }

    static let fileIcon = NSColor(name: "FlyderFileIcon") { appearance in
        guard Colors.appearance.accentDetails else { return secondaryText.resolved(for: appearance) }
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return accent.resolved(for: appearance).blended(withFraction: 0.4, of: isDark ? .white : .black) ?? accent
    }

    static let hover = NSColor(name: "FlyderHover") { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return (isDark ? NSColor.white : NSColor.black).withAlphaComponent(0.05)
    }

    /// Scrollbar thumbs, like Cursor's.
    static let scrollbarThumb = NSColor(name: "FlyderScrollbarThumb") { appearance in
        (appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor.white : NSColor.black).withAlphaComponent(0.14)
    }

    static let scrollbarThumbHover = NSColor(name: "FlyderScrollbarThumbHover") { appearance in
        (appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor.white : NSColor.black).withAlphaComponent(0.2)
    }

    /// The editor card (tab bar and editor): solid, like Cursor's editor, so text contrast
    /// doesn't depend on what's behind the window. Dark text is ~13.6:1 on it.
    static let card = NSColor(name: "FlyderCard") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0x17 / 255, green: 0x17 / 255, blue: 0x17 / 255, alpha: 1)
            : .white
    }

    /// The sidebar's card: fainter than the editor's, so the editor stays the main surface.
    static let sidebarCard = NSColor(name: "FlyderSidebarCard") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.025)
            : NSColor.white.withAlphaComponent(0.35)
    }

    /// The solid window background, as opaque as the `windowOpacity` setting.
    static let windowBase = NSColor(name: "FlyderWindowBase") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0x1B / 255, green: 0x1C / 255, blue: 0x1F / 255, alpha: 1)
            : NSColor(srgbRed: 0xEC / 255, green: 0xEC / 255, blue: 0xEE / 255, alpha: 1)
    }

    static let cardBorder = NSColor(name: "FlyderCardBorder") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.07)
            : NSColor.black.withAlphaComponent(0.07)
    }

    /// Hover on items that sit next to a selected one (tabs), fainter than `hover`
    /// so the two never look alike.
    static let subtleHover = NSColor(name: "FlyderSubtleHover") { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return (isDark ? NSColor.white : NSColor.black).withAlphaComponent(0.035)
    }

    /// Markdown headings (F19): a light shade of the accent (dark) or the accent (light).
    static let heading = NSColor(name: "FlyderHeading") { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let accent = accent.resolved(for: appearance)
        return isDark ? accent.blended(withFraction: 0.4, of: .white) ?? accent : accent
    }

    /// Markdown markup ("**", "`", link URLs): dimmer than text so the words stand out, and
    /// still 4.5:1 on the editor.
    static let markup = NSColor(name: "FlyderMarkup") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0x82 / 255, green: 0x82 / 255, blue: 0x8A / 255, alpha: 1)
            : NSColor(srgbRed: 0x6E / 255, green: 0x6E / 255, blue: 0x73 / 255, alpha: 1)
    }

    /// Bold Markdown text: full strength, a step above normal text.
    static let strongText = NSColor(name: "FlyderStrongText") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .white : .black
    }

    /// Behind inline Markdown code.
    static let inlineCodeBackground = NSColor(name: "FlyderInlineCodeBackground") { appearance in
        (appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor.white : NSColor.black).withAlphaComponent(0.07)
    }

    /// The band behind a Markdown code block. Translucent, so a selection under it shows.
    static let codeBlockBackground = NSColor(name: "FlyderCodeBlockBackground") { appearance in
        (appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor.white : NSColor.black).withAlphaComponent(0.045)
    }

    /// The bar left of a Markdown quote.
    static let quoteBar = NSColor(name: "FlyderQuoteBar") { appearance in
        (appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor.white : NSColor.black).withAlphaComponent(0.22)
    }

    /// Markdown code (F19): warm, and at least 4.5:1 on the window background.
    static let code = NSColor(name: "FlyderCode") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.98, green: 0.68, blue: 0.48, alpha: 1)
            : NSColor(srgbRed: 0.6, green: 0.22, blue: 0.05, alpha: 1)
    }

    /// Code in Markdown code blocks (F19), like One Dark / One Light. All 4.5:1 on the code band.
    static let codeKeyword = shades("FlyderCodeKeyword", dark: 0xC678DD, light: 0xA626A4)
    static let codeString = shades("FlyderCodeString", dark: 0x98C379, light: 0x3B7A1E)
    static let codeNumber = shades("FlyderCodeNumber", dark: 0xD19A66, light: 0x985800)
    static let codeComment = shades("FlyderCodeComment", dark: 0x8A8A92, light: 0x6E6E73)

    private static func shades(_ name: String, dark: UInt32, light: UInt32) -> NSColor {
        func color(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return NSColor(name: name) { appearance in
            color(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        }
    }

    /// Markdown link text (F19).
    static let link = NSColor(name: "FlyderLink") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.5, green: 0.72, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0, green: 0.35, blue: 0.75, alpha: 1)
    }

    /// Behind matched letters in search results. The letters keep the normal text color:
    /// accent-colored text on gray only reaches about 2-3:1.
    static let matchHighlight = NSColor(name: "FlyderMatchHighlight") { appearance in
        accent.resolved(for: appearance).withAlphaComponent(0.3)
    }
}

extension NSView {
    /// Redraws this view and everything in it, so colors that depend on
    /// `Colors.appearance` pick up a change.
    func redrawForAppearanceChange() {
        needsDisplay = true
        needsLayout = true
        subviews.forEach { $0.redrawForAppearanceChange() }
    }
}

private extension NSColor {
    /// This dynamic color as it looks in `appearance`.
    func resolved(for appearance: NSAppearance) -> NSColor {
        var color = self
        appearance.performAsCurrentDrawingAppearance { color = self.usingColorSpace(.sRGB) ?? self }
        return color
    }
}
