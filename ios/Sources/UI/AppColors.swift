import SwiftUI
import UIKit

/// Colors for text, at least 4.5:1 (WCAG AA) on every background of the app. The system's own
/// secondary, orange, green and red are fainter than that, above all in light mode. The accent
/// is `AccentColor` in the asset catalog. "Increase Contrast" makes them all stronger.
extension UIColor {
    /// Second-line text, instead of `.secondaryLabel`.
    static let quiet = shades(light: 0x5C5C63, dark: 0xB8B8C0, strongLight: 0x3C3C43, strongDark: 0xDCDCE2)
    /// Something needs attention.
    static let caution = shades(light: 0x9A4A00, dark: 0xFF9F3A, strongLight: 0x733700, strongDark: 0xFFBE7A)
    /// Added lines.
    static let positive = shades(light: 0x1A7032, dark: 0x4CD964, strongLight: 0x0F5122, strongDark: 0x86EB97)
    /// Removed lines, and actions that delete.
    static let negative = shades(light: 0xC0201C, dark: 0xFF7A73, strongLight: 0x8F100D, strongDark: 0xFFA8A3)

    private static func shades(light: Int, dark: Int, strongLight: Int, strongDark: Int) -> UIColor {
        UIColor { traits in
            let isStrong = traits.accessibilityContrast == .high
            let rgb = traits.userInterfaceStyle == .dark ? (isStrong ? strongDark : dark) : (isStrong ? strongLight : light)
            return UIColor(red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255, alpha: 1)
        }
    }
}

extension Color {
    static let quiet = Color(uiColor: .quiet)
    static let caution = Color(uiColor: .caution)
    static let positive = Color(uiColor: .positive)
    static let negative = Color(uiColor: .negative)
}

extension View {
    /// `navigationSubtitle`, which ignores a color of its own.
    func quietSubtitle(_ text: String) -> some View {
        toolbar { ToolbarItem(placement: .subtitle) { Text(text).font(.caption2).foregroundStyle(Color.quiet) } }
    }
}
