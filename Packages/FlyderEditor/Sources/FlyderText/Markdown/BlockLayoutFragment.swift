#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Draws a Markdown block behind its text: a code block's band or a quote's bar (F19), so they
/// always scroll and lay out with their lines. On the Mac it also draws its text `lift` points
/// higher, leaving its layout (and so the caret, selection and clicks) unchanged.
public final class BlockLayoutFragment: NSTextLayoutFragment {
    /// Mac only: how much higher the text is drawn (`EditorTextView.textLift`).
    public var lift: CGFloat = 0
    /// The editor's zoom.
    public var scale: CGFloat = 1
    private var block: Markdown.Block?
    /// Set with `block`; resolved for the current appearance when drawn.
    private var blockColor: PlatformColor?

    /// A fragment for `textElement`, with the Markdown block its styled text is in, if any.
    @MainActor
    public convenience init(for textElement: NSTextElement) {
        self.init(textElement: textElement, range: textElement.elementRange)
        guard let text = (textElement as? NSTextParagraph)?.attributedString, text.length > 0 else { return }
        block = (text.attributes(at: 0, effectiveRange: nil)[.flyderBlock] as? String).flatMap(Markdown.Block.init(rawValue:))
        if let block { blockColor = block == .quote ? EditorTheme.quoteBar : EditorTheme.codeBlockBackground }
    }

    /// How far a code block's band reaches past the text on each side, and its corners.
    private var bandOutset: CGFloat { (8 * scale).rounded() }
    private var bandRadius: CGFloat { 6 * scale }

    override public var renderingSurfaceBounds: CGRect {
        let bounds = super.renderingSurfaceBounds
        let lifted = bounds.union(bounds.offsetBy(dx: 0, dy: -lift))
        return blockRect.map(lifted.union) ?? lifted
    }

    /// Where the block is drawn, relative to the fragment.
    private var blockRect: CGRect? {
        guard let block else { return nil }
        // Up to the last line with text: after a final newline, the last fragment also holds
        // the empty line below it.
        let height = textLineFragments.last { $0.characterRange.length > 0 }?.typographicBounds.maxY ?? layoutFragmentFrame.height
        if block == .quote { return CGRect(x: -bandOutset, y: 0, width: (2 * scale).rounded(), height: height) }
        // The band spans the text's width; without wrapping, the visible width.
        var width = textLayoutManager?.textContainer?.size.width ?? 0
        if width > 10_000 || width <= 0 { width = textLayoutManager?.textViewportLayoutController.viewportBounds.width ?? 0 }
        return CGRect(x: -bandOutset, y: 0, width: width + bandOutset * 2, height: height)
    }

    override public func draw(at point: CGPoint, in context: CGContext) {
        if let block, let color = blockColor?.cgColor, let rect = blockRect?.offsetBy(dx: point.x, dy: point.y) {
            context.saveGState()
            if block == .quote {
                context.setFillColor(color)
                context.fill(rect)
            } else {
                // Rounded only at the block's first and last line: the shape reaches past
                // the other edges and is clipped there.
                var shape = rect
                if block != .codeStart { shape.origin.y -= bandRadius; shape.size.height += bandRadius }
                if block != .codeEnd { shape.size.height += bandRadius }
                context.clip(to: rect)
                context.addPath(CGPath(roundedRect: shape, cornerWidth: bandRadius, cornerHeight: bandRadius, transform: nil))
                context.setFillColor(color)
                context.fillPath()
            }
            context.restoreGState()
        }
        super.draw(at: CGPoint(x: point.x, y: point.y - lift), in: context)
    }
}
