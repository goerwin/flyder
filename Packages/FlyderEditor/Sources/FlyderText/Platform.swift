#if canImport(AppKit)
import AppKit
public typealias PlatformColor = NSColor
public typealias PlatformFont = NSFont
public typealias TextStorageEditActions = NSTextStorageEditActions
#elseif canImport(UIKit)
import UIKit
public typealias PlatformColor = UIColor
public typealias PlatformFont = UIFont
public typealias TextStorageEditActions = NSTextStorage.EditActions
#endif

/// Where a dynamic color is drawn.
struct ColorContext {
    let isDark: Bool
    /// "Increase contrast" is on.
    let isHighContrast: Bool
    /// A dynamic color (like the accent) as it looks here, in sRGB.
    let resolve: (PlatformColor) -> PlatformColor
}

extension PlatformColor {
    /// A color that follows light and dark mode and "Increase contrast".
    static func dynamic(_ make: @escaping (ColorContext) -> PlatformColor) -> PlatformColor {
        #if canImport(AppKit)
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            return make(ColorContext(
                isDark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua,
                isHighContrast: match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua,
                resolve: { color in
                    var resolved = color
                    appearance.performAsCurrentDrawingAppearance { resolved = color.usingColorSpace(.sRGB) ?? color }
                    return resolved
                }
            ))
        }
        #else
        UIColor { traits in
            make(ColorContext(
                isDark: traits.userInterfaceStyle == .dark,
                isHighContrast: traits.accessibilityContrast == .high,
                resolve: { $0.resolvedColor(with: traits) }
            ))
        }
        #endif
    }

    /// An sRGB color from 0xRRGGBB.
    static func srgb(_ hex: UInt32) -> PlatformColor {
        srgb(CGFloat(hex >> 16 & 0xFF) / 255, CGFloat(hex >> 8 & 0xFF) / 255, CGFloat(hex & 0xFF) / 255)
    }

    static func srgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> PlatformColor {
        #if canImport(AppKit)
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        #else
        UIColor(red: red, green: green, blue: blue, alpha: 1)
        #endif
    }

    /// This color moved `fraction` of the way to `other`.
    func blended(_ fraction: CGFloat, of other: PlatformColor) -> PlatformColor {
        #if canImport(AppKit)
        blended(withFraction: fraction, of: other) ?? self
        #else
        var (r1, g1, b1, a1, r2, g2, b2, a2) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        guard getRed(&r1, green: &g1, blue: &b1, alpha: &a1), other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2) else { return self }
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * fraction }
        return UIColor(red: mix(r1, r2), green: mix(g1, g2), blue: mix(b1, b2), alpha: mix(a1, a2))
        #endif
    }

    /// The system accent (the default caret and list marker color).
    public static var systemAccent: PlatformColor {
        #if canImport(AppKit)
        .controlAccentColor
        #else
        .tintColor
        #endif
    }

    public static var systemSecondaryText: PlatformColor {
        #if canImport(AppKit)
        .secondaryLabelColor
        #else
        .secondaryLabel
        #endif
    }
}

extension PlatformFont {
    var bold: PlatformFont {
        #if canImport(AppKit)
        NSFontManager.shared.convert(self, toHaveTrait: .boldFontMask)
        #else
        fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(.traitBold)).map { UIFont(descriptor: $0, size: pointSize) } ?? self
        #endif
    }

    var italic: PlatformFont {
        #if canImport(AppKit)
        NSFontManager.shared.convert(self, toHaveTrait: .italicFontMask)
        #else
        fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(.traitItalic)).map { UIFont(descriptor: $0, size: pointSize) } ?? self
        #endif
    }
}
