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

    /// Hints next to muted text (a tab's folder, when tabs share a name): a step fainter than
    /// `secondaryText`, still 4.5:1.
    static let tertiaryText = NSColor(name: "FlyderTertiaryText") { appearance in
        switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
        case .darkAqua: NSColor.white.withAlphaComponent(0.5)
        case .accessibilityHighContrastAqua: NSColor.black.withAlphaComponent(0.75)
        case .accessibilityHighContrastDarkAqua: NSColor.white.withAlphaComponent(0.75)
        default: NSColor.black.withAlphaComponent(0.56)
        }
    }

    /// Gitignored files in the sidebar: their name and icon, much fainter than
    /// `secondaryText` so they read as hidden. Below 4.5:1 on purpose, like VS Code.
    static let ignored = NSColor(name: "FlyderIgnored") { appearance in
        switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
        case .darkAqua: NSColor.white.withAlphaComponent(0.36)
        case .accessibilityHighContrastAqua: NSColor.black.withAlphaComponent(0.6)
        case .accessibilityHighContrastDarkAqua: NSColor.white.withAlphaComponent(0.6)
        default: NSColor.black.withAlphaComponent(0.36)
        }
    }

    /// A tab whose file is gone from disk, like VS Code's red. Darker than `systemRed` in light
    /// mode, which only reaches about 3.5:1 on white.
    static let deletedText = NSColor(name: "FlyderDeletedText") { appearance in
        switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
        case .darkAqua: NSColor(srgbRed: 0xFF / 255, green: 0x6B / 255, blue: 0x63 / 255, alpha: 1)
        case .accessibilityHighContrastAqua: NSColor(srgbRed: 0xA8 / 255, green: 0, blue: 0x10 / 255, alpha: 1)
        case .accessibilityHighContrastDarkAqua: NSColor(srgbRed: 0xFF / 255, green: 0x8C / 255, blue: 0x85 / 255, alpha: 1)
        default: NSColor(srgbRed: 0xD1 / 255, green: 0x1A / 255, blue: 0x2A / 255, alpha: 1)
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

    /// The editor card (tab bar and editor): solid by default, like Cursor's editor, so text
    /// contrast doesn't depend on what's behind the window (dark text is ~13.6:1 on it).
    /// `editorOpacity` below 1 trades that for glass.
    static let card = NSColor(name: "FlyderCard") { appearance in
        let solid = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0x17 / 255, green: 0x17 / 255, blue: 0x17 / 255, alpha: 1)
            : .white
        return solid.withAlphaComponent(Colors.appearance.editorOpacity)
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

    /// Hover on items that sit next to a selected one (tabs, list rows), fainter than
    /// `hover` and the inactive selection so they never look alike.
    static let subtleHover = NSColor(name: "FlyderSubtleHover") { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return (isDark ? NSColor.white : NSColor.black).withAlphaComponent(0.035)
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
