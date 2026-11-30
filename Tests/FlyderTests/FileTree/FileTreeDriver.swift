import AppKit
import XCTest
import FlyderCore
import OffscreenUI
@testable import Flyder

/// A folder window's sidebar on its own, offscreen, over a real temporary folder: used with
/// real keys and clicks, read by what it shows (row names, the highlighted row, muted rows).
@MainActor
final class FileTreeDriver {
    let fixture: Fixture
    let controller: FileTreeController
    let host: OffscreenWindow
    /// Files the sidebar asked to open (relative), and whether as a preview.
    private(set) var opened: [(path: String, preview: Bool)] = []
    private(set) var moves: [(from: String, to: String)] = []

    /// - Parameters:
    ///   - files: relative paths to create ("folder/" for an empty folder).
    ///   - ignored: relative paths the lister treats as gitignored.
    init(_ test: XCTestCase, files: [String], ignored: [String] = [], expanded: [String] = [], height: CGFloat = 400) throws {
        fixture = try Fixture(test)
        for file in files {
            if file.hasSuffix("/") {
                try FileManager.default.createDirectory(atPath: fixture.path(file), withIntermediateDirectories: true)
            } else {
                try fixture.write("", to: file)
            }
        }
        let actions = FileActions(fileSystem: fixture.fileSystem, dialogs: FakeDialogs())
        controller = FileTreeController(
            folder: fixture.folder, session: SidebarSession(expanded: expanded), lister: FakeLister(ignored: ignored),
            actions: actions, fileSystem: fixture.fileSystem
        )
        host = OffscreenWindow(controller.view, width: 260, height: height)
        controller.open = { [unowned self] path, preview in
            opened.append((relative(path), preview))
            // Like the window: the opened file becomes the active one, and the keyboard goes
            // to its editor.
            controller.reveal(path)
            host.window.makeFirstResponder(nil)
        }
        // Like the window: the move is reported, and comes back to the tree.
        actions.onMoved = { [unowned self] in
            moves.append((relative($0), relative($1)))
            controller.pathDidMove(from: $0, to: $1)
        }
        reload()
    }

    private func relative(_ path: String) -> String {
        controller.index.relativePath(of: path) ?? path
    }

    /// Lists the folder again and waits for the rows to change (or 2 s).
    func reload() {
        let before = rows
        controller.reload()
        host.wait { rows != before }
    }

    // MARK: What it shows

    private var outline: NSOutlineView { controller.view.firstDescendant(of: NSOutlineView.self)! }

    /// The rows' names, top to bottom.
    var rows: [String] { (0..<outline.numberOfRows).map { label(ofRow: $0).stringValue } }

    /// The highlighted row's name.
    var selected: String? {
        outline.selectedRow >= 0 ? label(ofRow: outline.selectedRow).stringValue : nil
    }

    /// Rows drawn in the faded color (gitignored).
    var muted: [String] {
        (0..<outline.numberOfRows).map { label(ofRow: $0) }.filter { $0.textColor == Colors.ignored }.map(\.stringValue)
    }

    func toolTip(of name: String) -> String? { label(ofRow: row(name)).toolTip }

    /// What VoiceOver reads for `name`'s row: its icon's description, then its name.
    func spoken(_ name: String) -> [String] {
        let cell = outline.view(atColumn: 0, row: row(name), makeIfNecessary: true)!
        return [cell.firstDescendant(of: NSImageView.self)?.image?.accessibilityDescription ?? "", label(ofRow: row(name)).stringValue]
    }

    /// The keyboard is in the tree.
    var hasKeyboard: Bool { host.firstResponder === outline }

    /// Whether `name`'s row is fully inside the visible part of the list.
    func isVisible(_ name: String) -> Bool {
        outline.visibleRect.contains(outline.rect(ofRow: row(name)))
    }

    /// The text field of a row being renamed.
    var editedName: NSText? { host.firstResponder as? NSText }

    // MARK: Using it

    func click(_ name: String, count: Int = 1) {
        let rect = outline.rect(ofRow: row(name))
        outline.scrollRowToVisible(row(name))
        host.click(NSPoint(x: rect.minX + 60, y: rect.midY), in: outline, count: count)
    }

    /// Selects a row with the keyboard in the tree, as after clicking it.
    func select(_ name: String) {
        controller.focus()
        outline.selectRowIndexes([row(name)], byExtendingSelection: false)
    }

    func press(_ shortcut: String) { host.press(shortcut) }
    func type(_ text: String) { host.type(text) }

    private func row(_ name: String) -> Int {
        guard let index = rows.firstIndex(of: name) else { preconditionFailure("no \(name) row in \(rows)") }
        return index
    }

    private func label(ofRow row: Int) -> NSTextField {
        let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: true)!
        return cell.firstDescendant(of: NSTextField.self)!
    }
}
