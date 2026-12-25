import UIKit

/// Which drags open the drawer: sideways ones from anywhere in the left half, unless they
/// mean something else there.
@MainActor
enum DrawerSwipe {
    /// Whether a finger that lands on a view could open the drawer.
    /// - Parameters:
    ///   - point: where, in `container`.
    ///   - view: what's under it.
    static func canStart(at point: CGPoint, on view: UIView?, in container: UIView) -> Bool {
        guard point.x < container.bounds.midX else { return false }
        return !sequence(first: view, next: \.?.superview).contains {
            if let text = $0 as? UITextView, text.hasHandle(at: container.convert(point, to: text)) { return true }
            return ($0 as? UIScrollView)?.canScrollLeft ?? false
        }
    }

    /// A vertical drag scrolls instead.
    static func isOpening(_ velocity: CGPoint) -> Bool { velocity.x > abs(velocity.y) }
}

private extension UIScrollView {
    /// Whether there's something hidden on its left.
    var canScrollLeft: Bool { isScrollEnabled && contentOffset.x > -adjustedContentInset.left + 0.5 }
}

private extension UITextView {
    /// Whether a finger there would grab the caret or an end of the selection.
    func hasHandle(at point: CGPoint) -> Bool {
        guard isFirstResponder, let range = selectedTextRange else { return false }
        return [range.start, range.end].contains { caretRect(for: $0).insetBy(dx: -22, dy: -22).contains(point) }
    }
}
