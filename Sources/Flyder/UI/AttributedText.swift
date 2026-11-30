import AppKit

extension NSMutableAttributedString {
    /// Ends the text in "…" when it doesn't fit on one line. An attributed string's own paragraph
    /// style wins over the label's line break mode, so it has to be set on the text itself.
    func truncateTail() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: length))
    }

    /// Puts `color` behind the matched `ranges`, counted in characters of the text (NSRange
    /// counts UTF-16 units, which differ for "ñ" or emoji). Ranges past the end are skipped.
    func highlight(_ ranges: [Range<Int>], with color: NSColor) {
        let text = string
        for range in ranges {
            guard let start = text.index(text.startIndex, offsetBy: range.lowerBound, limitedBy: text.endIndex),
                  let end = text.index(start, offsetBy: range.count, limitedBy: text.endIndex) else { continue }
            addAttribute(.backgroundColor, value: color, range: NSRange(start..<end, in: text))
        }
    }
}
