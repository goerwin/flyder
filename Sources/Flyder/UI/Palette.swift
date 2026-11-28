import AppKit

/// Shared colors. They adapt to light/dark mode and to "Increase contrast", and text
/// colors keep at least WCAG AA contrast (4.5:1) on the translucent window background.
@MainActor
enum Palette {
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

    /// Background of selected rows and the active tab. Selection is shown by background
    /// only, never by font weight or borders, so nothing changes size.
    static let selection = NSColor(name: "FlyderSelection") { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let isHighContrast = appearance.name.rawValue.contains("HighContrast")
        return (isDark ? NSColor.white : NSColor.black).withAlphaComponent(isHighContrast ? 0.22 : 0.1)
    }

    static let hover = NSColor(name: "FlyderHover") { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return (isDark ? NSColor.white : NSColor.black).withAlphaComponent(0.05)
    }

    /// Behind matched letters in search results. The letters keep the normal text color:
    /// accent-colored text on gray only reaches about 2-3:1.
    static let matchHighlight = NSColor(name: "FlyderMatchHighlight") { _ in
        NSColor.controlAccentColor.withAlphaComponent(0.3)
    }
}
