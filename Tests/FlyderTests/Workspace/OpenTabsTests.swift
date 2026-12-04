import XCTest
import AppKit
import FlyderEditor
import FlyderText
import FlyderCore
@testable import Flyder

/// Edge cases of restored tabs and changes on disk that the e2e suite doesn't reach.
@MainActor
final class OpenTabsTests: XCTestCase {
    func testFilesAreColoredByExtensionOrShellStartupFileName() throws {
        let fixture = try Fixture(self)
        let expected: [String: Highlighting] = [
            "notes.md": .markdown, "config.JSON": .code(.json), "settings.jsonc": .code(.json),
            "app.ts": .code(.javascript), "view.jsx": .code(.javascript), "build.sh": .code(.shell),
            ".zshrc": .code(.shell), ".zprofile": .code(.shell), "zshrc.txt": .plain, "log.txt": .plain, "Makefile": .plain
        ]
        var list = TabList()
        let ids = try expected.keys.sorted().map { name in (name, list.open(path: try fixture.write("{}", to: name)).id) }
        let tabs = fixture.restore(list)
        for (name, id) in ids {
            guard case .document(let document, _) = tabs.show(id) else { return XCTFail("\(name) not shown") }
            XCTAssertEqual(document.engine.highlighting, expected[name], name)
        }
    }

    func testATabReadToAskAboutItKeepsItsRestoredPlaceUntilShown() throws {
        let fixture = try Fixture(self)
        let path = try fixture.write("on disk", to: "a.md")
        fixture.unsavedFiles.byPath[path] = try fixture.backup("unsaved text")
        var list = TabList()
        let tab = list.open(path: path)
        let tabs = fixture.restore(list, states: [tab.id: TabSession(selection: 4, scrollY: 0)])
        XCTAssertTrue(tabs.hasUnsaved(tab), "known before reading the file")

        // Closing the window reads it to ask about saving, without showing it.
        let document = try XCTUnwrap(tabs.document(loading: tab))
        XCTAssertEqual(document.engine.text, "unsaved text")
        var backups: [UUID: String] = [:]
        XCTAssertEqual(tabs.session(backups: &backups)[tab.id]?.selection, 4, "a session saved now keeps the place")

        guard case .document(_, let restored) = tabs.show(tab.id) else { return XCTFail("not shown") }
        XCTAssertEqual(restored?.selection, 4, "put back the first time it's shown")
        guard case .document(_, nil) = tabs.show(tab.id) else { return XCTFail("put back only once") }
    }

    func testARestoredTabWhoseFileIsGoneClosesUnlessItHasUnsavedText() throws {
        let fixture = try Fixture(self)
        let kept = fixture.path("kept.md")
        fixture.unsavedFiles.byPath[kept] = try fixture.backup("only copy")
        var list = TabList()
        let gone = list.open(path: fixture.path("gone.md"))
        let withText = list.open(path: kept)
        let tabs = fixture.restore(list)

        XCTAssertNil(tabs.show(gone.id))
        XCTAssertEqual(tabs.list.tabs.map(\.id), [withText.id])
        guard case .document(let document, _) = tabs.show(withText.id) else { return XCTFail("not shown") }
        XCTAssertEqual(document.engine.text, "only copy")
        XCTAssertEqual(document.url?.path, kept, "saving recreates the file")
    }

    func testOpeningAFileReplacesABlankUntitledTabButNotOneWithText() throws {
        let fixture = try Fixture(self)
        let tabs = fixture.restore(TabList())
        tabs.openUntitled()
        let a = try tabs.open(path: try fixture.write("a", to: "a.md"))
        XCTAssertEqual(tabs.list.tabs.map(\.id), [a.id], "the blank Untitled tab gave its place")

        let untitled = tabs.openUntitled()
        guard case .document(let document, _) = tabs.show(untitled.id) else { return XCTFail("not shown") }
        document.engine.text = "draft"
        let b = try tabs.open(path: try fixture.write("b", to: "b.md"))
        XCTAssertEqual(tabs.list.tabs.map(\.id), [a.id, untitled.id, b.id], "an Untitled tab with text stays")
    }

    func testUnsavedTextStillShowsWhenItsFileIsNoLongerText() throws {
        let fixture = try Fixture(self)
        let path = fixture.path("a.md")
        try Data([0x00, 0x01, 0x02]).write(to: URL(fileURLWithPath: path))
        fixture.unsavedFiles.byPath[path] = try fixture.backup("my notes")
        let tabs = fixture.restore(TabList())

        let tab = try tabs.open(path: path)

        guard case .document(let document, _) = tabs.show(tab.id) else { return XCTFail("shown as not text") }
        XCTAssertEqual(document.engine.text, "my notes")
        XCTAssertTrue(document.isDirty)
    }

    func testTabsNotReadYetFollowTheirFilesOnDisk() throws {
        let fixture = try Fixture(self)
        var list = TabList()
        let tab = list.open(path: try fixture.write("first", to: "a.md"))
        let tabs = fixture.restore(list)
        tabs.checkFiles()  // after launch: stamps the files

        try FileManager.default.moveItem(atPath: fixture.path("a.md"), toPath: fixture.path("b.md"))
        tabs.checkFiles()
        XCTAssertEqual(tabs.list.tabs.first?.path, fixture.path("b.md"))

        try fixture.write("second", to: "b.md")
        tabs.checkFiles()
        XCTAssertFalse(tabs.hasConflict(tab.id), "nothing read, nothing to conflict with")
        guard case .document(let document, _) = tabs.show(tab.id) else { return XCTFail("not shown") }
        XCTAssertEqual(document.engine.text, "second")
    }

    func testTrashingAFolderClosesItsCleanTabsAndKeepsUnsavedOnes() throws {
        let fixture = try Fixture(self)
        let unsaved = try fixture.write("disk", to: "docs/unsaved.md")
        fixture.unsavedFiles.byPath[unsaved] = try fixture.backup("mine")
        var list = TabList()
        let clean = list.open(path: try fixture.write("x", to: "docs/clean.md"))
        let kept = list.open(path: unsaved)
        let outside = list.open(path: try fixture.write("y", to: "docs-old.md"))
        let tabs = fixture.restore(list)

        tabs.pathWasTrashed(fixture.path("docs"))
        XCTAssertEqual(tabs.list.tabs.map(\.id), [kept.id, outside.id], "a sibling with a similar name stays")
        XCTAssertNil(tabs.list.tabs.first { $0.id == clean.id })
        XCTAssertTrue(tabs.isDeleted(try XCTUnwrap(tabs.list.tabs.first)))
    }
}

extension OpenTabsTests {
    func testEditingAPreviewKeepsItEvenWhenItOpenedWithUnsavedText() throws {
        let fixture = try Fixture(self)
        let clean = try fixture.write("on disk", to: "clean.md")
        let kept = try fixture.write("on disk", to: "kept.md")
        fixture.unsavedFiles.byPath[kept] = try fixture.backup("unsaved text")
        let tabs = fixture.restore(TabList())

        for path in [clean, kept] {
            let id = try tabs.open(path: path, preview: true).id
            guard case .document(let document, _) = tabs.show(id) else { return XCTFail("not shown") }
            type(" more", in: document)
            XCTAssertEqual(tabs.list.tabs.first { $0.id == id }?.isPreview, false, path)
        }
    }

    /// What the editor does when the user types.
    private func type(_ text: String, in document: Document) {
        document.engine.text += text
        (document.engine as? TextViewEngine)?.textDidChange(Notification(name: NSText.didChangeNotification))
    }
}
