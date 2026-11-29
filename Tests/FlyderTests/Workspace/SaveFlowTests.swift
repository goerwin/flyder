import XCTest
import FlyderCore
@testable import Flyder

/// Closing unsaved tabs when saving doesn't go as planned (the e2e suite covers the plain
/// Save / Don't Save answers).
@MainActor
final class SaveFlowTests: XCTestCase {
    func testClosingStopsAtTheFirstFileThatCantBeSaved() async throws {
        let fixture = try Fixture(self)
        let first = try fixture.write("old", to: "a.md")
        let second = try fixture.write("old", to: "gone/b.md")
        let third = try fixture.write("old", to: "c.md")
        for path in [first, second, third] { fixture.unsavedFiles.byPath[path] = try fixture.backup("new") }
        var list = TabList()
        let ids = [first, second, third].map { list.open(path: $0).id }
        let tabs = fixture.restore(list)
        try FileManager.default.removeItem(atPath: fixture.path("gone"))
        let dialogs = FakeDialogs()
        let saving = SaveFlow(tabs: tabs, dialogs: dialogs, fileSystem: fixture.fileSystem) { nil }

        let closes = await saving.confirmClosing(ids)

        XCTAssertFalse(closes)
        XCTAssertEqual(dialogs.asked, ["save a.md, b.md, c.md?", "b.md's folder is gone"])
        XCTAssertEqual(fixture.read("a.md"), "new")
        XCTAssertEqual(fixture.read("c.md"), "old", "not saved after the failure")
        XCTAssertTrue(tabs.hasUnsaved(list.tabs[1]), "the text is kept")
    }

    func testClosingAnUntitledTabAsksWhereToSaveIt() async throws {
        let fixture = try Fixture(self)
        var list = TabList()
        let tab = list.openUntitled()
        let tabs = fixture.restore(list, states: [tab.id: TabSession(unsaved: try fixture.backup("draft"))])
        let dialogs = FakeDialogs()
        let saving = SaveFlow(tabs: tabs, dialogs: dialogs, fileSystem: fixture.fileSystem) { fixture.folder }

        let cancelled = await saving.confirmClosing([tab.id])
        XCTAssertFalse(cancelled, "cancelling the save panel keeps the tab")

        dialogs.location = URL(fileURLWithPath: fixture.path("draft.md"))
        let saved = await saving.confirmClosing([tab.id])
        XCTAssertTrue(saved)
        XCTAssertEqual(fixture.read("draft.md"), "draft")
        XCTAssertEqual(tabs.list.tabs.first?.path, fixture.path("draft.md"))
    }
}
