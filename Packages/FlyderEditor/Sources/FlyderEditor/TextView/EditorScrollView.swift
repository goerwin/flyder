import AppKit
import FlyderText

/// The editor's scroll view. The find bar (Cmd+F) sits above the text: AppKit gives the text a
/// top inset as tall as the bar, but in a window it doesn't move the text down, so the bar covered
/// the first lines. Here the text stays where it was below the bar when the bar shows, hides or
/// changes height (Replace adds a row).
@MainActor
final class EditorScrollView: NSScrollView {
    /// Wraps the text view that `NSTextView.scrollableTextView()` sets up.
    static func wrapping(_ made: NSScrollView) -> EditorScrollView {
        let scrollView = EditorScrollView(frame: made.frame)
        scrollView.borderType = made.borderType
        scrollView.hasVerticalScroller = made.hasVerticalScroller
        scrollView.hasHorizontalScroller = made.hasHorizontalScroller
        scrollView.autoresizingMask = made.autoresizingMask
        let documentView = made.documentView
        made.documentView = nil
        scrollView.documentView = documentView
        return scrollView
    }

    /// The text's top edge as it lays out (the line just below the bar), in document points.
    private var textTop: CGFloat { contentView.bounds.origin.y + contentView.contentInsets.top }

    override var isFindBarVisible: Bool {
        get { super.isFindBarVisible }
        set { keepingTextInPlace { super.isFindBarVisible = newValue } }
    }

    override func findBarViewDidChangeHeight() {
        keepingTextInPlace { super.findBarViewDidChangeHeight() }
    }

    private func keepingTextInPlace(_ change: () -> Void) {
        let top = textTop
        change()
        tile()
        let origin = NSPoint(x: contentView.bounds.origin.x, y: top - contentView.contentInsets.top)
        guard origin != contentView.bounds.origin else { return }
        contentView.scroll(to: origin)
        reflectScrolledClipView(contentView)
    }
}
