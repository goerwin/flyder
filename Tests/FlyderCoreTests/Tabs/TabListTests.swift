import XCTest
@testable import FlyderCore

final class TabListTests: XCTestCase {
    private func paths(_ list: TabList) -> [String?] { list.tabs.map(\.path) }

    func testOpeningInsertsAfterActiveTabAndActivatesIt() {
        var list = TabList()
        list.open(path: "/a")
        list.open(path: "/b")
        list.activate(list.tab(withPath: "/a")!.id)
        list.open(path: "/c")
        XCTAssertEqual(paths(list), ["/a", "/c", "/b"])
        XCTAssertEqual(list.active?.path, "/c")
    }

    func testOpeningAnOpenFileFocusesItsTabInsteadOfDuplicating() {
        var list = TabList()
        list.open(path: "/a")
        list.open(path: "/b")
        list.open(path: "/a")
        XCTAssertEqual(paths(list), ["/a", "/b"])
        XCTAssertEqual(list.active?.path, "/a")
    }

    func testPreviewReplacesThePreviousPreviewInPlace() {
        var list = TabList()
        list.open(path: "/a")
        list.open(path: "/p1", preview: true)
        list.open(path: "/b")
        list.open(path: "/p2", preview: true)
        XCTAssertEqual(paths(list), ["/a", "/p2", "/b"])
        XCTAssertEqual(list.tabs.filter(\.isPreview).map(\.path), ["/p2"])
    }

    func testPermanentOpenOrPromoteStopsTheTabBeingReplaced() {
        var list = TabList()
        list.open(path: "/p1", preview: true)
        list.open(path: "/p1")
        list.open(path: "/p2", preview: true)
        list.promote(list.tab(withPath: "/p2")!.id)
        list.open(path: "/p3", preview: true)
        XCTAssertEqual(paths(list), ["/p1", "/p2", "/p3"])
    }

    func testClosingActivatesRightNeighborThenLeftAtTheEnd() {
        var list = TabList()
        ["/a", "/b", "/c"].forEach { list.open(path: $0) }
        list.activate(list.tab(withPath: "/b")!.id)
        list.close(list.tab(withPath: "/b")!.id)
        XCTAssertEqual(list.active?.path, "/c")
        list.close(list.tab(withPath: "/c")!.id)
        XCTAssertEqual(list.active?.path, "/a")
        list.close(list.tab(withPath: "/a")!.id)
        XCTAssertNil(list.active)
        XCTAssertTrue(list.isEmpty)
    }

    func testReopenClosedRestoresMostRecentFirstAndSkipsPreviewsAndOpenFiles() {
        var list = TabList()
        ["/a", "/b"].forEach { list.open(path: $0) }
        list.open(path: "/p", preview: true)
        list.close(list.tab(withPath: "/a")!.id)
        list.close(list.tab(withPath: "/b")!.id)
        list.close(list.tab(withPath: "/p")!.id)
        list.open(path: "/b")
        XCTAssertEqual(list.reopenClosed()?.path, "/a")
        XCTAssertNil(list.reopenClosed())
    }

    func testNumberedActivationAndCmd9GoesToLast() {
        var list = TabList()
        ["/a", "/b", "/c"].forEach { list.open(path: $0) }
        list.activate(number: 1)
        XCTAssertEqual(list.active?.path, "/a")
        list.activate(number: 3)
        XCTAssertEqual(list.active?.path, "/c", "the number of the last tab")
        list.activate(number: 1)
        list.activate(number: 9)
        XCTAssertEqual(list.active?.path, "/c")
        list.activate(number: 5)
        XCTAssertEqual(list.active?.path, "/c")
    }

    func testNextAndPreviousWrapAround() {
        var list = TabList()
        ["/a", "/b", "/c"].forEach { list.open(path: $0) }
        list.activate(offset: 1)
        XCTAssertEqual(list.active?.path, "/a")
        list.activate(offset: -1)
        XCTAssertEqual(list.active?.path, "/c")
    }

    func testMovingTheActiveTab() {
        var list = TabList()
        ["/a", "/b", "/c", "/d"].forEach { list.open(path: $0) }
        list.activate(number: 1)
        list.moveActive(.right)
        XCTAssertEqual(paths(list), ["/b", "/a", "/c", "/d"])
        list.moveActive(.last)
        XCTAssertEqual(paths(list), ["/b", "/c", "/d", "/a"])
        list.moveActive(.right)
        XCTAssertEqual(paths(list), ["/b", "/c", "/d", "/a"])
        list.moveActive(.first)
        XCTAssertEqual(paths(list), ["/a", "/b", "/c", "/d"])
        list.moveActive(.left)
        XCTAssertEqual(paths(list), ["/a", "/b", "/c", "/d"])
        XCTAssertEqual(list.active?.path, "/a")
    }

    func testDragMovesTabToFinalIndex() {
        var list = TabList()
        ["/a", "/b", "/c"].forEach { list.open(path: $0) }
        list.move(list.tab(withPath: "/a")!.id, to: 2)
        XCTAssertEqual(paths(list), ["/b", "/c", "/a"])
        list.move(list.tab(withPath: "/a")!.id, to: 0)
        XCTAssertEqual(paths(list), ["/a", "/b", "/c"])
    }

    func testSaveAsGivesUntitledTabAPathAndMakesItPermanent() {
        var list = TabList()
        let tab = list.openUntitled()
        list.setPath("/new.md", for: tab.id)
        XCTAssertEqual(list.active?.path, "/new.md")
        XCTAssertFalse(list.active!.isPreview)
    }
}
