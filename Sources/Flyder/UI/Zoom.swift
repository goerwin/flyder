import AppKit

/// Whole-window zoom (the `windowZoom` setting, F32). UI sizes go through it when views
/// are built; changing the setting rebuilds the windows.
@MainActor
enum Zoom {
    static var factor: CGFloat = 1

    /// A layout size, rounded to whole points so lines and edges stay sharp.
    static func size(_ points: CGFloat) -> CGFloat { (points * factor).rounded() }

    /// A font size (text renders sharp at any size).
    static func text(_ points: CGFloat) -> CGFloat { points * factor }
}
