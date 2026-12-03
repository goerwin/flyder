import XCTest
import FlyderCore
@testable import Flyder

/// What a file's history holds after the user saves, keeps or throws away text.
@MainActor
final class FileHistoryTests: XCTestCase {
    private var fixture: Fixture!

    override func setUp() async throws {
        fixture = try Fixture(self)
    }

    /// A tab on `name` whose file holds `disk`, shown with `unsaved` text when given.
    private func open(_ name: String, disk: String, unsaved: String? = nil) throws -> (OpenTabs, UUID, Document) {
        let path = try fixture.write(disk, to: name)
        if let unsaved { fixture.unsavedFiles.byPath[path] = try fixture.backup(unsaved) }
        var list = TabList()
        let id = list.open(path: path).id
        let tabs = fixture.restore(list)
        let document = try XCTUnwrap(tabs.document(loading: list.tabs[0]))
        tabs.checkFiles()
        return (tabs, id, document)
    }

    private func versions(of name: String) -> [String] {
        let path = fixture.path(name)
        return fixture.history.versions(of: path).map { "\($0.reason): \(fixture.history.text(of: $0, of: path) ?? "?")" }
    }

    private func saving(_ tabs: OpenTabs, _ dialogs: FakeDialogs = FakeDialogs()) -> SaveFlow {
        SaveFlow(tabs: tabs, dialogs: dialogs, fileSystem: fixture.fileSystem) { [fixture] in fixture!.folder }
    }

    func testSavingKeepsTheFileAsItWasBeforeAndTheSavedText() async throws {
        let (tabs, id, document) = try open("a.md", disk: "first", unsaved: "second")

        await saving(tabs).save(id)
        XCTAssertEqual(versions(of: "a.md"), ["saved: second", "original: first"])

        document.engine.text += " edit"
        await saving(tabs).save(id)
        XCTAssertEqual(versions(of: "a.md"), ["saved: second edit", "original: first"], "a save minutes later replaces the last one")
    }

    func testKeepMineThenSaveKeepsWhatAnotherAppWrote() async throws {
        let (tabs, id, _) = try open("a.md", disk: "first", unsaved: "mine")
        try fixture.write("theirs", to: "a.md")
        tabs.checkFiles()
        XCTAssertTrue(tabs.hasConflict(id))

        try tabs.resolveConflict(id, reload: false)
        await saving(tabs).save(id)

        XCTAssertEqual(versions(of: "a.md"), ["saved: mine", "original: theirs"])
    }

    func testReloadKeepsTheUnsavedTextItThrowsAway() throws {
        let (tabs, id, document) = try open("a.md", disk: "first", unsaved: "mine")
        try fixture.write("theirs", to: "a.md")
        tabs.checkFiles()

        try tabs.resolveConflict(id, reload: true)

        XCTAssertEqual(document.engine.text, "theirs")
        XCTAssertEqual(versions(of: "a.md"), ["discarded: mine"])
    }

    func testDontSaveKeepsTheUnsavedText() async throws {
        let (tabs, id, _) = try open("a.md", disk: "first", unsaved: "mine")
        let dialogs = FakeDialogs()
        dialogs.choice = .dontSave

        let closes = await saving(tabs, dialogs).confirmClosing([id])

        XCTAssertTrue(closes)
        XCTAssertEqual(fixture.read("a.md"), "first")
        XCTAssertEqual(versions(of: "a.md"), ["discarded: mine"])
    }

    func testCleanTabsAndNewFilesHaveNothingToKeepFromBefore() async throws {
        let (tabs, clean, _) = try open("clean.md", disk: "same")
        let (emptyTabs, empty, _) = try open("empty.md", disk: "", unsaved: "first words")
        var list = tabs.list
        let untitled = list.openUntitled()
        tabs.list = list
        _ = tabs.document(loading: untitled)
        tabs.document(untitled.id)?.engine.text = "draft"
        let dialogs = FakeDialogs()
        dialogs.choice = .dontSave
        dialogs.location = URL(fileURLWithPath: fixture.path("new.md"))

        _ = await saving(tabs, dialogs).confirmClosing([clean])
        await saving(tabs, dialogs).save(untitled.id)
        await saving(emptyTabs).save(empty)

        XCTAssertEqual(versions(of: "clean.md"), [])
        XCTAssertEqual(versions(of: "new.md"), ["saved: draft"])
        XCTAssertEqual(versions(of: "empty.md"), ["saved: first words"], "an empty file made with New File")
    }
}
