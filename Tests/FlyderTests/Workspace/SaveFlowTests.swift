import XCTest
import FlyderCore
import OffscreenUI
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

    func testAFailedSaveKeepsTheTextUnsaved() async throws {
        let fixture = try Fixture(self)
        let path = try fixture.write("old", to: "locked/a.md")
        fixture.unsavedFiles.byPath[path] = try fixture.backup("new")
        var list = TabList()
        let id = list.open(path: path).id
        let tabs = fixture.restore(list)
        let document = try XCTUnwrap(tabs.document(loading: list.tabs[0]))
        let host = OffscreenWindow(document.engine.view, width: 400, height: 200)
        document.engine.focus()
        let dialogs = FakeDialogs()
        let saving = SaveFlow(tabs: tabs, dialogs: dialogs, fileSystem: fixture.fileSystem) { nil }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: fixture.path("locked"))
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fixture.path("locked")) }

        let saved = await saving.save(id)
        // Typing and deleting a letter leaves the text as it was before the save.
        host.press("cmd+right")
        host.type("x")
        host.press("backspace")

        XCTAssertFalse(saved)
        XCTAssertEqual(dialogs.asked, ["error"])
        XCTAssertEqual(fixture.read("locked/a.md"), "old")
        XCTAssertTrue(tabs.hasUnsaved(list.tabs[0]), "still unsaved, so it's kept and asked about")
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

    func testSavingThroughASymlinkSavesTheFileItPointsTo() async throws {
        let fixture = try Fixture(self)
        let source = try fixture.write("old", to: "source.md")
        let link = fixture.path("link.md")
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "source.md")
        fixture.unsavedFiles.byPath[link] = try fixture.backup("new")
        var list = TabList()
        let id = list.open(path: link).id
        let tabs = fixture.restore(list)
        _ = tabs.document(loading: list.tabs[0]) // shown
        let saving = SaveFlow(tabs: tabs, dialogs: FakeDialogs(), fileSystem: fixture.fileSystem) { nil }

        let saved = await saving.save(id)

        XCTAssertTrue(saved)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link), "source.md", "still a link")
        XCTAssertEqual(try String(contentsOfFile: source, encoding: .utf8), "new")
    }
}
