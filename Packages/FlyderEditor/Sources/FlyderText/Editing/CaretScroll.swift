import Foundation

/// How the editor scrolls when the keyboard moves the caret, like VS Code with smooth scrolling.
public enum CaretScroll {
    /// How long a scroll takes, like VS Code's smooth scrolling.
    public static let duration: TimeInterval = 0.125

    /// The scroll position (the view's top edge) that shows the caret's line with `margin`
    /// points of room above and below it, scrolling as little as possible. The margin shrinks
    /// when the view is too short for it on both sides.
    /// - Parameters:
    ///   - caret: the caret line's top and bottom, in document coordinates.
    ///   - top: the current scroll position (where an ongoing scroll is headed).
    public static func target(caret: ClosedRange<CGFloat>, top: CGFloat, height: CGFloat, contentHeight: CGFloat, margin: CGFloat) -> CGFloat {
        let margin = max(min(margin, (height - (caret.upperBound - caret.lowerBound)) / 2), 0)
        var y = top
        if caret.lowerBound - margin < y {
            y = caret.lowerBound - margin
        } else if caret.upperBound + margin > y + height {
            y = caret.upperBound + margin - height
        }
        return min(max(y, 0), max(contentHeight - height, 0))
    }

    /// The position `progress` (0 to 1) of the way through a scroll from `from` to `to`. It
    /// slows down into the target. A jump longer than 2.5 views animates only its first and
    /// last stretch and skips the middle, like VS Code, so it stays quick and doesn't draw
    /// everything in between.
    public static func position(from: CGFloat, to: CGFloat, viewport: CGFloat, progress: Double) -> CGFloat {
        guard progress < 1 else { return to }
        let progress = max(progress, 0)
        func easeOut(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * CGFloat(1 - pow(1 - t, 3)) }
        guard abs(to - from) > 2.5 * viewport else { return easeOut(from, to, progress) }
        let stretch = (to > from ? 0.75 : -0.75) * viewport
        let cut = 0.33
        return progress < cut
            ? easeOut(from, from + stretch, progress / cut)
            : easeOut(to - stretch, to, (progress - cut) / (1 - cut))
    }
}
