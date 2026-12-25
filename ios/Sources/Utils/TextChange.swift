import Foundation

/// The one stretch of text that differs between two versions of a text.
struct TextChange: Equatable {
    /// What was replaced, in the old text (UTF-16).
    let range: NSRange
    let text: String

    init(from old: String, to new: String) {
        let (a, b) = (Array(old.utf16), Array(new.utf16))
        let shortest = min(a.count, b.count)
        var start = 0
        while start < shortest, a[start] == b[start] { start += 1 }
        var end = 0
        while end < shortest - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        // Never between the halves of an emoji.
        if start > 0, UTF16.isLeadSurrogate(a[start - 1]) { start -= 1 }
        if end > 0, UTF16.isTrailSurrogate(a[a.count - end]) { end -= 1 }
        range = NSRange(location: start, length: a.count - start - end)
        text = String(decoding: b[start..<(b.count - end)], as: UTF16.self)
    }

    /// Where a caret in the old text is in the new one.
    func moved(_ caret: Int) -> Int {
        let added = text.utf16.count
        if caret >= NSMaxRange(range), caret > 0 { return caret + added - range.length }
        return min(caret, range.location + added)
    }
}
