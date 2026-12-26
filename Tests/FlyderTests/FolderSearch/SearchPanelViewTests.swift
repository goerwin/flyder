import XCTest
import FlyderCore
import OffscreenUI
@testable import Flyder

/// The Cmd+Shift+F panel (F28), offscreen, used with the keyboard.
@MainActor
final class SearchPanelViewTests: XCTestCase {
    private let panel = SearchPanelView()
    private var host: OffscreenWindow!
    private var opened: [String] = []
    private var closed = false

    override func setUp() async throws {
        host = OffscreenWindow(panel, width: 300, height: 400)
        panel.onOpenMatch = { [unowned self] path, match in opened.append("\(path):\(match.line)") }
        panel.onClose = { [unowned self] in closed = true }
        panel.focus(selection: "milk")
        panel.show(SearchResults(files: [
            FileMatches(path: "story.md", matches: [LineMatch(line: 1, text: "The milkman came.", ranges: [4..<8])]),
            FileMatches(path: "notes/list.md", matches: [LineMatch(line: 2, text: "- buy milk", ranges: [6..<10])])
        ]))
    }

    private var selected: String? {
        let outline = panel.firstDescendant(of: NSOutlineView.self)!
        guard outline.selectedRow >= 0 else { return nil }
        return outline.view(atColumn: 0, row: outline.selectedRow, makeIfNecessary: true)?.firstDescendant(of: NSTextField.self)?.stringValue
    }

    private var fieldHasKeyboard: Bool {
        (host.firstResponder as? NSText)?.delegate === panel.firstDescendant(of: SearchField.self)?.firstDescendant(of: NSTextField.self)
    }

    func testDownGoesFromTheFieldToTheFirstMatchAndReturnOpensTheSelectedOne() {
        host.press("down")
        XCTAssertEqual(selected, "The milkman came.")
        host.press("down", times: 2)  // past the next file's row
        XCTAssertEqual(selected, "- buy milk")
        host.press("enter")
        XCTAssertEqual(opened, ["notes/list.md:2"])
    }

    func testUpOnTheFirstRowGoesBackToTheField() {
        host.press("down")
        host.press("up", times: 2)
        XCTAssertTrue(fieldHasKeyboard)
        XCTAssertNil(selected)
    }

    func testEscapeInTheResultsClosesThePanel() {
        host.press("down")
        host.press("escape")
        XCTAssertTrue(closed)
    }
}
