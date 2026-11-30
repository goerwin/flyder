import AppKit

extension NSMutableAttributedString {
    /// Ends the text in "…" when it doesn't fit on one line. An attributed string's own paragraph
    /// style wins over the label's line break mode, so it has to be set on the text itself.
    func truncateTail() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: length))
    }
}
