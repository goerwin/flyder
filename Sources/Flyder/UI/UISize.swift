import AppKit

/// The sizes of every button and field, so controls next to each other always match.
///
/// - Controls in the same row use the same size: `medium`, or `small` in a thin bar.
/// - Controls inside another one (the options in a search field) are `small`.
/// - A `FlatButton` is an icon (a square), words, or an icon and words. All three have the same
///   height, and the same space on each side of their words.
/// - Icons that explain themselves are bare; buttons with words, and buttons that belong
///   together, go in a `ButtonGroup`, which has the same box as fields.
@MainActor
enum UISize {
    case small, medium

    var height: CGFloat { Zoom.size(self == .small ? 22 : 28) }
    var cornerRadius: CGFloat { Zoom.size(self == .small ? 5 : 6) }
    var text: CGFloat { Zoom.text(self == .small ? 11 : 12) }
    /// The space on each side of a button's words.
    var padding: CGFloat { Zoom.size(self == .small ? 8 : 10) }
    /// The space between controls next to each other.
    static var gap: CGFloat { Zoom.size(6) }
}
