import XCTest
import OffscreenUI
@testable import Flyder

/// The palette's list (F27), offscreen, used with the keyboard.
@MainActor
final class PaletteViewTests: XCTestCase {
    private let palette = PaletteView(placeholder: "Search")
    private var host: OffscreenWindow!
    /// What a search finds, for any query.
    private var found = ["a.md", "b.md", "c.md", "d.md"]

    override func setUp() async throws {
        host = OffscreenWindow(palette, width: 700, height: 500)
        palette.search = { [unowned self] _ in .now(found.map { PaletteView.Row(title: $0) {} }) }
        palette.setQuery("")
        palette.focus()
    }

    private var selected: String? {
        let table = palette.firstDescendant(of: NSTableView.self)!
        guard table.selectedRow >= 0 else { return nil }
        return table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true)?.firstDescendant(of: NSTextField.self)?.stringValue
    }

    func testANewFileListKeepsTheRowTheUserIsOn() {
        // Cmd+P lists the folder again in the background, and shows the new list when it lands.
        host.press("down", times: 2)
        XCTAssertEqual(selected, "c.md")
        found.insert("new.md", at: 0)
        palette.refresh()
        XCTAssertEqual(selected, "c.md")
    }

    func testANewQueryStartsAtTheTop() {
        host.press("down", times: 2)
        host.type("x")
        XCTAssertEqual(selected, "a.md")
    }

    private var saysNoResults: Bool {
        palette.allDescendants(of: NSTextField.self).contains { $0.stringValue == "No results" && !$0.isHiddenOrHasHiddenAncestor }
    }

    func testAQueryThatFindsNothingSaysSo() {
        XCTAssertFalse(saysNoResults)
        found = []
        host.type("zz")
        XCTAssertTrue(saysNoResults)
        found = ["a.md"]
        host.type("a")
        XCTAssertFalse(saysNoResults)
    }
}
