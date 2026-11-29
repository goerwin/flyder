import AppKit
import FlyderCore

extension NSAttributedString.Key {
    /// On every character of a line: the code fence still open after that line, so
    /// restyling can start at any line (F19).
    static let flyderFence = NSAttributedString.Key("FlyderFence")
    /// On every character of a line in a code block or quote: its `Markdown.Block` raw
    /// value, drawn behind the text by the editor.
    static let flyderBlock = NSAttributedString.Key("FlyderBlock")
}

/// Colors Markdown in a text storage (F19). Opening a file styles it all in the
/// background; typing restyles only the edited lines, and the lines after them only
/// while a code fence opened or closed by the edit changes them.
@MainActor
final class MarkdownStyler: NSObject, NSTextStorageDelegate {
    private let storage: NSTextStorage
    private let base: [NSAttributedString.Key: Any]
    private let styles: [Markdown.Style: [NSAttributedString.Key: Any]]
    /// The "#" of a heading: the accent, like list markers.
    private let headingMarker: [NSAttributedString.Key: Any]
    private var task: Task<Void, Never>?
    /// While the whole text is being styled: where the unstyled part starts.
    private var unstyledFrom: Int?
    /// While true, edits aren't restyled (the whole text is being replaced).
    var isPaused = false

    init(storage: NSTextStorage, base: [NSAttributedString.Key: Any]) {
        self.storage = storage
        self.base = base
        let font = base[.font] as? NSFont ?? .monospacedSystemFont(ofSize: 15, weight: .regular)
        let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        let paragraph = base[.paragraphStyle] as? NSParagraphStyle ?? .default
        var styles: [Markdown.Style: [NSAttributedString.Key: Any]] = [
            .syntax: [.foregroundColor: Colors.markup],
            .strong: [.font: bold, .foregroundColor: Colors.strongText],
            .emphasis: [.font: italic],
            .code: [.foregroundColor: Colors.code, .backgroundColor: Colors.inlineCodeBackground],
            .link: [.foregroundColor: Colors.link, .underlineStyle: NSUnderlineStyle.single.rawValue],
            .listMarker: [.foregroundColor: Colors.accent, .font: bold],
            .quote: [.foregroundColor: Colors.secondaryText, .font: italic]
        ]
        // Bigger top headings show a note's outline at a glance; each gets a line height to fit.
        for level in 1...6 {
            let scale: CGFloat = level == 1 ? 1.45 : level == 2 ? 1.2 : 1
            let headingFont = NSFont(descriptor: bold.fontDescriptor, size: (font.pointSize * scale).rounded()) ?? bold
            let headingParagraph = (paragraph.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
            let lineHeight = EditorTextView.lineHeight(for: headingFont)
            headingParagraph.minimumLineHeight = lineHeight
            headingParagraph.maximumLineHeight = lineHeight
            styles[.heading(level: level)] = [.font: headingFont, .paragraphStyle: headingParagraph, .foregroundColor: Colors.heading]
        }
        self.styles = styles
        headingMarker = [.foregroundColor: Colors.accent]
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
        let fence = location > 0 ? storage.attribute(.flyderFence, at: location - 1, effectiveRange: nil) as? String : nil
        task = Task { [weak self] in
            let lines = await Task.detached(priority: .userInitiated) { Markdown.document(text, from: location, fence: fence) }.value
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
        var fence = location > 0 ? storage.attribute(.flyderFence, at: location - 1, effectiveRange: nil) as? String : nil
        let editEnd = NSMaxRange(edited)
        while location < string.length {
            let range = string.lineRange(for: NSRange(location: location, length: 0))
            let oldFence = storage.attribute(.flyderFence, at: NSMaxRange(range) - 1, effectiveRange: nil) as? String
            let line = Markdown.line(string.substring(with: range), fence: fence)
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
        let isHeading = line.spans.contains { if case .heading = $0.style { true } else { false } }
        for span in line.spans {
            guard var attributes = styles[span.style] else { continue }
            if isHeading, span.style == .syntax { attributes = headingMarker }
            storage.addAttributes(attributes, range: NSRange(location: range.location + span.range.location, length: span.range.length))
        }
    }
}
