import AppKit
import FlyderCore

/// The measures shared by the rows of the search results (F28).
@MainActor
enum ResultRow {
    static var height: CGFloat { Zoom.size(26) }
    static var fileGap: CGFloat { Zoom.size(6) }
    static var arrowX: CGFloat { Zoom.size(8) }
    static var arrowWidth: CGFloat { Zoom.size(16) }
    static var iconX: CGFloat { Zoom.size(30) }
    /// Where file names start, and lines too unless their numbers are very long.
    static var textX: CGFloat { Zoom.size(52) }
    /// As far from the edge as the text inside the selection's background is on the left.
    static var trailing: CGFloat { Zoom.size(14) }
    /// The guide line under a file, below the middle of its arrow.
    static var guideX: CGFloat { arrowX + arrowWidth / 2 }
    static var numberX: CGFloat { guideX + Zoom.size(6) }
    static var numberGap: CGFloat { Zoom.size(8) }
    static var numberFont: NSFont { .monospacedDigitSystemFont(ofSize: Zoom.text(11), weight: .regular) }

    /// Wide enough for the longest line number of the results.
    static func numberWidth(lastLine: Int) -> CGFloat {
        let digits = String(repeating: "0", count: String(lastLine).count) as NSString
        return max(textX - numberGap - numberX, digits.size(withAttributes: [.font: numberFont]).width.rounded(.up))
    }
}

/// A file: icon, name, folder and match count.
@MainActor
final class FileCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("SearchResultFile")
    private let label = NSTextField(labelWithString: "")
    private let icon = NSImageView()
    private let count = BadgeView()

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        icon.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: "File")
        icon.symbolConfiguration = .init(pointSize: Zoom.text(12), weight: .regular)
        icon.contentTintColor = Colors.fileIcon
        label.maximumNumberOfLines = 1
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // The name first: it's also the order VoiceOver reads them in.
        for view in [label, icon, count] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            // The row's top may have some space, to set files apart.
            view.centerYAnchor.constraint(equalTo: bottomAnchor, constant: -ResultRow.height / 2).isActive = true
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: ResultRow.iconX),
            icon.widthAnchor.constraint(equalToConstant: Zoom.size(16)),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: ResultRow.textX),
            label.trailingAnchor.constraint(lessThanOrEqualTo: count.leadingAnchor, constant: Zoom.size(-8)),
            count.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -ResultRow.trailing)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(file path: String, count: Int) {
        let name = (path as NSString).lastPathComponent
        let folder = (path as NSString).deletingLastPathComponent
        let text = NSMutableAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: Zoom.text(13), weight: .medium), .foregroundColor: NSColor.labelColor])
        if !folder.isEmpty {
            text.append(NSAttributedString(string: "  " + folder, attributes: [.font: NSFont.systemFont(ofSize: Zoom.text(11)), .foregroundColor: Colors.secondaryText]))
        }
        text.truncateTail()
        label.attributedStringValue = text
        self.count.text = "\(count)"
        showToolTip(path, on: label)
        setAccessibilityLabel("\(path), \(count) match\(count == 1 ? "" : "es")")
    }
}

/// A match: its line number and the line, with the matches highlighted.
@MainActor
final class MatchCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("SearchResultMatch")
    private let label = NSTextField(labelWithString: "")
    private let number = NSTextField(labelWithString: "")
    private var numberWidth: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        number.font = ResultRow.numberFont
        number.textColor = Colors.tertiaryText
        number.alignment = .right
        // One line: a long one ends in "…" (the full text is in the tooltip).
        label.maximumNumberOfLines = 1
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [label, number] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        // Labels leave 2pt on each side of their text.
        let labelInset: CGFloat = 2
        numberWidth = number.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            numberWidth,
            number.leadingAnchor.constraint(equalTo: leadingAnchor, constant: ResultRow.numberX - labelInset),
            number.firstBaselineAnchor.constraint(equalTo: label.firstBaselineAnchor),
            label.leadingAnchor.constraint(equalTo: number.trailingAnchor, constant: ResultRow.numberGap - labelInset),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -ResultRow.trailing),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ match: LineMatch, numberWidth: CGFloat) {
        let preview = match.preview()
        let text = NSMutableAttributedString(string: preview.text, attributes: [.font: NSFont.systemFont(ofSize: Zoom.text(12)), .foregroundColor: NSColor.labelColor])
        text.highlight(preview.ranges, with: Colors.matchHighlight)
        text.truncateTail()
        label.attributedStringValue = text
        number.stringValue = "\(match.line)"
        self.numberWidth.constant = numberWidth + 4
        let line = match.text.trimmingCharacters(in: .whitespaces)
        // Minified files can have huge lines; a tooltip only needs the start.
        showToolTip(line.count > 500 ? String(line.prefix(500)) + "…" : line, on: label)
        setAccessibilityLabel("Line \(match.line): \(match.text)")
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        Colors.cardBorder.setFill()
        NSRect(x: ResultRow.guideX, y: 0, width: 1, height: bounds.height).fill()
    }
}

private extension NSTableCellView {
    /// On the row and its text, so it shows anywhere on the row.
    func showToolTip(_ text: String, on label: NSTextField) {
        toolTip = text
        label.toolTip = text
    }
}
