import XCTest
import FlyderCore
import OffscreenUI
@testable import Flyder

/// The tab bar (F13, F16) on its own, offscreen: real clicks and drags, read by the tabs'
/// names and where they're drawn.
@MainActor
final class TabBarTests: XCTestCase {
    private let bar = TabBarView()
    private var host: OffscreenWindow!
    private var list = TabList()
    private var selected: [String] = []
    private var promoted: [String] = []
    private var moves: [(String, Int)] = []

    override func setUp() async throws {
        // Sized by the window before it shows tabs, as in the app.
        host = OffscreenWindow(bar, width: 600, height: 38)
        for name in ["one.md", "two.md", "three.md"] { _ = list.open(path: "/notes/" + name) }
        list.activate(number: 1)
        show()
        bar.onSelect = { [unowned self] id in selected.append(name(id)) }
        bar.onPromote = { [unowned self] id in promoted.append(name(id)) }
        // Like the window: the tab list moves the tab, and the bar shows the new order.
        bar.onMove = { [unowned self] id, index in
            moves.append((name(id), index))
            list.move(id, to: index)
            show()
        }
    }

    private func show() {
        bar.update(list.tabs.map { tab in
            TabBarView.Item(id: tab.id, title: name(tab.id), toolTip: nil, isPreview: false, isDeleted: false, isDirty: false, isActive: tab.id == list.activeID)
        })
        host.window.layoutIfNeeded()
    }

    private func name(_ id: UUID) -> String { (list.tabs.first { $0.id == id }!.path! as NSString).lastPathComponent }

    /// The tabs' names, left to right as drawn.
    private var names: [String] {
        tabs.sorted { $0.frame.minX < $1.frame.minX }.map { $0.accessibilityLabel() ?? "" }
    }

    private var tabs: [NSView] { (bar.accessibilityChildren() as? [NSView]) ?? [] }

    private func frame(_ name: String) -> NSRect {
        let tab = tabs.first { $0.accessibilityLabel() == name }!
        return bar.convert(tab.bounds, from: tab)
    }

    private func center(_ name: String) -> NSPoint { NSPoint(x: frame(name).midX, y: frame(name).midY) }

    func testTabsKeepTheirSizeAndPlaceWhenTheActiveTabChanges() {
        let before = ["one.md", "two.md", "three.md"].map(frame)
        list.activate(number: 3)
        show()
        XCTAssertEqual(["one.md", "two.md", "three.md"].map(frame), before)
    }

    func testClickingATabSelectsItAndADoubleClickKeepsItsPreviewOpen() {
        host.click(center("two.md"), in: bar)
        XCTAssertEqual(selected, ["two.md"])
        host.click(center("three.md"), in: bar, count: 2)
        XCTAssertEqual(promoted, ["three.md"])
        XCTAssertTrue(moves.isEmpty, "a click isn't a drag")
    }

    func testWhileDraggingTheOtherTabsMakeRoomAndTheOrderChangesOnlyOnTheDrop() {
        let oneLeft = frame("one.md").minX
        host.press(at: center("one.md"), in: bar)
        host.drag(to: NSPoint(x: center("two.md").x + 30, y: center("one.md").y), in: bar)
        XCTAssertEqual(frame("two.md").minX, oneLeft, accuracy: 1, "the next tab slid into the dragged tab's place")
        XCTAssertTrue(moves.isEmpty)
        host.release(at: NSPoint(x: center("two.md").x + 30, y: center("one.md").y), in: bar)
        XCTAssertEqual(moves.map(\.1), [1])
        XCTAssertEqual(names, ["two.md", "one.md", "three.md"])
    }

    func testASmallDragThatPassesNoNeighborKeepsTheOrder() {
        let start = center("three.md")
        host.press(at: start, in: bar)
        host.drag(to: NSPoint(x: start.x + 10, y: start.y), in: bar)
        host.release(at: NSPoint(x: start.x + 10, y: start.y), in: bar)
        XCTAssertEqual(names, ["one.md", "two.md", "three.md"])
    }

    func testASqueezedTabCutsTheFolderHintBeforeTheName() {
        bar.update((0..<8).map { index in
            TabBarView.Item(
                id: UUID(), title: "notes.md", hint: "a-long-folder-\(index)", toolTip: nil,
                isPreview: false, isDeleted: false, isDirty: false, isActive: index == 0
            )
        })
        host.window.layoutIfNeeded()
        let names = bar.allDescendants(of: NSTextField.self).filter { $0.stringValue == "notes.md" }
        XCTAssertEqual(names.count, 8)
        for name in names {
            XCTAssertGreaterThanOrEqual(name.frame.width, ceil(name.intrinsicContentSize.width), "the name shows whole")
        }
    }
}
