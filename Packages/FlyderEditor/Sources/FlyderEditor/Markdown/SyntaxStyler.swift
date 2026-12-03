import AppKit

extension NSAttributedString.Key {
    /// On every character of a line: the code fence still open after that line, so
    /// restyling can start at any line (F19).
    static let flyderFence = NSAttributedString.Key("FlyderFence")
    /// On every character of a line in a code block or quote: its `Markdown.Block` raw
    /// value, drawn behind the text by the editor.
    static let flyderBlock = NSAttributedString.Key("FlyderBlock")
}

/// Colors Markdown or JSON in a text storage (F19). Opening a file styles it all in the
/// background; typing restyles only the edited lines, and the lines after them only
/// while a code fence (or block comment) opened or closed by the edit changes them.
@MainActor
final class SyntaxStyler: NSObject, NSTextStorageDelegate {
    private let storage: NSTextStorage
    private let highlighting: Highlighting
    private let base: [NSAttributedString.Key: Any]
    private let styles: [Markdown.Style: [NSAttributedString.Key: Any]]
    /// The "#" of a heading: the accent, like list markers.
    private let headingMarker: [NSAttributedString.Key: Any]
    private var task: Task<Void, Never>?
    /// While the whole text is being styled: where the unstyled part starts.
    private var unstyledFrom: Int?
    /// While true, edits aren't restyled (the whole text is being replaced).
    var isPaused = false

    init(storage: NSTextStorage, highlighting: Highlighting, base: [NSAttributedString.Key: Any], theme: EditorTheme) {
        self.storage = storage
        self.highlighting = highlighting
        self.base = base
        let font = base[.font] as? NSFont ?? .monospacedSystemFont(ofSize: 15, weight: .regular)
        let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        styles = [
            .syntax: [.foregroundColor: EditorTheme.markup],
            .strong: [.font: bold, .foregroundColor: EditorTheme.strongText],
            .emphasis: [.font: italic],
            .code: [.foregroundColor: EditorTheme.code, .backgroundColor: EditorTheme.inlineCodeBackground],
            .link: [.foregroundColor: EditorTheme.link, .underlineStyle: NSUnderlineStyle.single.rawValue],
            .listMarker: [.foregroundColor: theme.accent, .font: bold],
            .quote: [.foregroundColor: theme.secondaryText, .font: italic],
            // Same size as the text: styling never moves text around (see FEATURES F19).
            .heading: [.font: bold, .foregroundColor: theme.heading],
            .codeKeyword: [.foregroundColor: EditorTheme.codeKeyword],
            .codeString: [.foregroundColor: EditorTheme.codeString],
            .codeNumber: [.foregroundColor: EditorTheme.codeNumber],
            .codeComment: [.foregroundColor: EditorTheme.codeComment],
            .codeKey: [.foregroundColor: EditorTheme.codeKey]
        ]
        headingMarker = [.foregroundColor: theme.accent]
        super.init()
        storage.delegate = self
    }

    /// Lines styled per main-thread turn when styling a whole text, so a large file
    /// never freezes typing or scrolling (about 10ms per chunk).
    static let chunkSize = 1500

    /// Styles the whole text: parsed off the main thread, applied in chunks.
    func styleAll() { style(from: 0) }

    /// Styles from the line at `location` to the end. An edit meanwhile cancels this,
    /// and it resumes where it stopped (restyling styled text is much slower).
    private func style(from location: Int) {
        task?.cancel()
        unstyledFrom = location
        let text = storage.string
        let fence = location > 0 ? storage.attribute(.flyderFence, at: location - 1, effectiveRange: nil) as? Markdown.Fence : nil
        let highlighting = highlighting
        task = Task { [weak self] in
            let lines = await Task.detached(priority: .userInitiated) { highlighting.document(text, from: location, after: fence) }.value
            var start = 0
            while start < lines.count {
                guard let self, !Task.isCancelled else { return }
                let chunk = lines[start..<min(start + Self.chunkSize, lines.count)]
                storage.beginEditing()
                for (range, line) in chunk { apply(line, at: range) }
                storage.endEditing()
                start += Self.chunkSize
                guard start < lines.count, let last = chunk.last else { break }
                unstyledFrom = NSMaxRange(last.range)
                await Task.yield()
            }
            guard let self, !Task.isCancelled else { return }
            task = nil
            unstyledFrom = nil
        }
    }

    /// Back to plain text.
    func stop() {
        task?.cancel()
        storage.delegate = nil
        storage.setAttributes(base, range: NSRange(location: 0, length: storage.length))
    }

    nonisolated func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange, changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        MainActor.assumeIsolated {
            guard !isPaused else { return }
            restyle(editedRange)
            // Edited while the whole text was being styled: continue with the new text.
            guard var unstyled = unstyledFrom else { return }
            // Text before the unstyled part moved it; `restyle` covered the edited lines.
            if editedRange.location < unstyled { unstyled = max(unstyled + delta, NSMaxRange(editedRange)) }
            let string = storage.string as NSString
            style(from: string.lineRange(for: NSRange(location: min(unstyled, string.length), length: 0)).location)
        }
    }

    private func restyle(_ edited: NSRange) {
        let string = storage.string as NSString
        var location = string.lineRange(for: NSRange(location: min(edited.location, string.length), length: 0)).location
        var fence = location > 0 ? storage.attribute(.flyderFence, at: location - 1, effectiveRange: nil) as? Markdown.Fence : nil
        let editEnd = NSMaxRange(edited)
        while location < string.length {
            let range = string.lineRange(for: NSRange(location: location, length: 0))
            let oldFence = storage.attribute(.flyderFence, at: NSMaxRange(range) - 1, effectiveRange: nil) as? Markdown.Fence
            let line = highlighting.line(string.substring(with: range), after: fence)
            apply(line, at: range)
            fence = line.fence
            location = NSMaxRange(range)
            // Past the edit, stop once a line ends in the same fence state as before.
            if location >= editEnd, fence == oldFence { break }
        }
    }

    private func apply(_ line: Markdown.Line, at range: NSRange) {
        storage.setAttributes(base, range: range)
        if let fence = line.fence { storage.addAttribute(.flyderFence, value: fence, range: range) }
        if let block = line.block { storage.addAttribute(.flyderBlock, value: block.rawValue, range: range) }
        let isHeading = line.spans.contains { $0.style == .heading }
        for span in line.spans {
            guard var attributes = styles[span.style] else { continue }
            if isHeading, span.style == .syntax { attributes = headingMarker }
            storage.addAttributes(attributes, range: NSRange(location: range.location + span.range.location, length: span.range.length))
        }
    }
}
