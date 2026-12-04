import FlyderCore
import XCTest
@testable import FlyderMobile

@MainActor
final class FolderModelTests: XCTestCase {
    private let notes = URL(fileURLWithPath: "/iCloud/Notes")
    private var bookmarks: FakeBookmarks!
    private var memory: InMemoryStateMemory!
    private var folders: [URL: InMemoryFolder] = [:]
    private var folder: InMemoryFolder { folders[notes]! }
    private var historyRoot: URL!
    private var history: HistoryWriter!

    override func setUp() {
        historyRoot = FileManager.default.temporaryDirectory.appending(path: "history-\(UUID())")
        history = HistoryWriter(store: FileHistoryStore(root: historyRoot))
        bookmarks = FakeBookmarks()
        memory = InMemoryStateMemory()
        folders = [notes: InMemoryFolder(["todo.md": "- [ ] milk", "work/plan.md": "# Plan", "work/log.md": "log", "ideas.md": "x"])]
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: historyRoot)
    }

    private func makeModel() -> FolderModel {
        FolderModel(bookmarks: bookmarks, memory: memory, connect: { [folders] in folders[$0] ?? InMemoryFolder() }, history: history, autosavePause: {
            try await Task.sleep(for: .seconds(60))
        })
    }

    private func savedFolder(_ state: SavedState = SavedState()) -> SavedState {
        var state = state
        state.folderBookmark = FakeBookmarks.bookmark(notes.path)
        return state
    }

    // MARK: Folder

    func testFirstLaunchShowsOnboarding() async {
        let model = makeModel()
        await model.launch()
        XCTAssertEqual(model.screen, .onboarding(message: nil))
    }

    func testAChosenFolderOpensAndComesBackOnTheNextLaunch() async {
        let model = makeModel()
        await model.choose(notes)
        XCTAssertEqual(model.screen, .folder(name: "Notes"))
        XCTAssertEqual(model.tree.map(\.name), ["work", "ideas.md", "todo.md"])
        XCTAssertEqual(bookmarks.accessed, [notes])

        let relaunched = makeModel()
        await relaunched.launch()
        XCTAssertEqual(relaunched.screen, .folder(name: "Notes"))
    }

    func testAStaleBookmarkIsMadeAgain() async {
        memory.state.folderBookmark = FakeBookmarks.bookmark(notes.path, stale: true)
        await makeModel().launch()
        XCTAssertEqual(memory.state.folderBookmark, FakeBookmarks.bookmark(notes.path))
    }

    func testAGoneFolderShowsOnboardingWithAMessage() async {
        memory.state = savedFolder()
        bookmarks.gone = [notes.path]
        let unresolvable = makeModel()
        await unresolvable.launch()
        guard case .onboarding(let message?) = unresolvable.screen else { return XCTFail("\(unresolvable.screen)") }
        XCTAssertFalse(message.isEmpty)

        bookmarks.gone = []
        folder.isMissing = true
        let unlistable = makeModel()
        await unlistable.launch()
        XCTAssertEqual(unlistable.screen, .onboarding(message: "“Notes” can't be found. Open it again."))
        XCTAssertNotNil(memory.state.folderBookmark, "kept, in case the folder comes back")
        XCTAssertEqual(bookmarks.accessed, [])
    }

    func testChoosingAnotherFolderStartsFreshAndStopsAccessToTheFirst() async {
        let other = URL(fileURLWithPath: "/iCloud/Other")
        folders[other] = InMemoryFolder(["a.md": "a"])
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("todo.md")
        await model.choose(other)
        XCTAssertEqual(bookmarks.accessed, [other])
        XCTAssertNil(model.file)
        XCTAssertEqual(model.recent, [])
        XCTAssertEqual(memory.state.recent.paths, [])
    }

    // MARK: Restoring

    func testRelaunchReopensTheFileWhereYouWere() async {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("todo.md")
        await model.openFile("work/plan.md")
        model.editorMoved(caret: 3, scroll: 120)
        model.toggle("work")
        await model.flush()

        let relaunched = makeModel()
        await relaunched.launch()
        XCTAssertEqual(relaunched.file?.path, "work/plan.md")
        XCTAssertEqual(relaunched.file?.document?.text, "# Plan")
        XCTAssertEqual(relaunched.file?.caret, 3)
        XCTAssertEqual(relaunched.file?.scroll, 120)
        XCTAssertEqual(relaunched.expanded, [], "closed by hand, so it stays closed")
        XCTAssertEqual(relaunched.recent, ["todo.md"])
    }

    func testAGoneLastFileFallsBackToTheMostRecentOne() async {
        var state = savedFolder()
        state.file = "gone.md"
        state.recent = RecentItems(paths: ["gone.md", "also-gone.md", "ideas.md"])
        memory.state = state
        let model = makeModel()
        await model.launch()
        XCTAssertEqual(model.file?.path, "ideas.md")
        XCTAssertEqual(model.file?.caret, 0)
    }

    func testOpeningAFileOpensItsFolderInTheTree() async {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("work/plan.md")
        XCTAssertEqual(model.expanded, ["work"])
    }

    func testRecentShowsThreeExistingFilesButTheOpenOne() async {
        let model = makeModel()
        await model.choose(notes)
        for path in ["todo.md", "work/plan.md", "work/log.md", "ideas.md"] { await model.openFile(path) }
        XCTAssertEqual(model.recent, ["work/log.md", "work/plan.md", "todo.md"])
        folder.files["work/log.md"] = nil
        await model.refresh()
        XCTAssertEqual(model.recent, ["work/plan.md", "todo.md"])
    }

    // MARK: Files

    func testOpeningFiles() async {
        folder.files["photo.png"] = Data([0x89, 0x50, 0, 0])
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("photo.png")
        XCTAssertEqual(model.file?.content, .unsupported)
        await model.refresh()
        folder.files["todo.md"] = nil
        await model.openFile("todo.md")
        guard case .failed = model.file?.content else { return XCTFail("\(String(describing: model.file))") }
    }

    func testAFileOnlyInICloudShowsLoadingUntilItIsDownloaded() async {
        folder.inCloud = ["todo.md"]
        let model = makeModel()
        await model.choose(notes)

        let opening = Task { await model.openFile("todo.md") }
        while model.file == nil { await Task.yield() }
        XCTAssertEqual(model.file?.content, .downloading)
        folder.downloads.open()
        await opening.value
        XCTAssertEqual(model.file?.document?.text, "- [ ] milk")
    }

    func testEditsAreSavedBeforeAnotherFileOpensAndWhenFlushed() async {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("todo.md")
        model.file?.document?.edit("- [x] milk")
        await model.openFile("work/plan.md")
        XCTAssertEqual(folder.text("todo.md"), "- [x] milk")

        model.file?.document?.edit("# Plans")
        await model.flush()
        XCTAssertEqual(folder.text("work/plan.md"), "# Plans")
    }

    func testNewNotesGoNextToTheOpenFileAndTakeTheKeyboard() async {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("work/plan.md")
        await model.newNote()
        XCTAssertEqual(model.file?.path, "work/Untitled.md")
        XCTAssertEqual(model.file?.startsTyping, true)
        XCTAssertEqual(folder.text("work/Untitled.md"), "")
        await model.newNote()
        XCTAssertEqual(model.file?.path, "work/Untitled 2.md")
        XCTAssertTrue(model.filter("untitled").contains { $0.path == "work/Untitled 2.md" }, "listed")
    }

    func testRenamingKeepsTheTextAndRecent() async throws {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("work/plan.md")
        await model.openFile("todo.md")
        model.file?.document?.edit("- [x] milk")
        try await model.rename(to: " shopping.md ")
        XCTAssertEqual(model.file?.path, "shopping.md")
        XCTAssertEqual(model.file?.document?.text, "- [x] milk", "edits saved first")
        XCTAssertNil(folder.files["todo.md"])
        XCTAssertEqual(memory.state.recent.paths, ["shopping.md", "work/plan.md"])

        do {
            try await model.rename(to: "ideas.md")
            XCTFail("the name is taken")
        } catch {
            XCTAssertEqual(model.file?.path, "shopping.md")
        }
    }

    // MARK: History

    /// A model on todo.md ("- [ ] milk"), edited to `text` and saved.
    private func editedTodo(_ text: String = "- [x] milk") async -> FolderModel {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("todo.md")
        model.file?.document?.edit(text)
        await model.flush()
        return model
    }

    func testTheFirstSaveKeepsTheFileAsItWas() async {
        let model = await editedTodo()
        model.file?.document?.edit("- [x] milk\n- [ ] eggs")
        await model.flush()
        // The two saves are minutes apart at most, so they're one version: the current text,
        // which isn't listed.
        XCTAssertEqual(model.versions().map(\.text), ["- [ ] milk"])
        XCTAssertEqual(model.versions().map(\.version.reason), [.original])
        XCTAssertEqual(model.versions().first.map { [$0.changes.added, $0.changes.removed] }, [1, 2], "restoring it: +1 line, −2")
    }

    func testRestoringKeepsTheReplacedTextAsAVersion() async {
        let model = await editedTodo()
        model.file?.document?.edit("- [x] milk!") // unsaved: kept as "Before a restore"
        let original = model.versions().first { $0.version.reason == .original }!
        await model.restore(original.text)
        XCTAssertTrue(model.versions().contains { $0.version.reason == .beforeRestore && $0.text == "- [x] milk!" })
        XCTAssertEqual(folder.text("todo.md"), "- [ ] milk")
        XCTAssertEqual(model.file?.document?.text, "- [ ] milk")
        XCTAssertTrue(model.versions().contains { $0.text == "- [x] milk" }, "the replaced text can be restored in turn")
    }

    func testRevertGoesBackToTheOpenedText() async {
        let model = await editedTodo()
        XCTAssertTrue(model.canRevert)
        await model.revert()
        XCTAssertEqual(folder.text("todo.md"), "- [ ] milk")
        XCTAssertFalse(model.canRevert)
    }

    func testRenamedFilesKeepTheirHistory() async throws {
        let model = await editedTodo()
        try await model.rename(to: "shopping.md")
        XCTAssertEqual(model.versions().map(\.text), ["- [ ] milk"])
    }

    func testDeletedFilesCanBeRestoredWithTheirLastText() async throws {
        let model = await editedTodo()
        await model.openFile("ideas.md")
        await model.openFile("todo.md")
        model.file?.document?.edit("- [x] milk\n- [ ] bread") // not saved yet
        try await model.delete()
        XCTAssertNil(folder.files["todo.md"])
        XCTAssertEqual(model.file?.path, "ideas.md", "the most recent other file")
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(folder.files["todo.md"], "the pending save doesn't bring it back")

        let deleted = model.deletedFiles()
        XCTAssertEqual(deleted.map(\.path), ["todo.md"])
        XCTAssertEqual(deleted.first?.text, "- [x] milk\n- [ ] bread", "unsaved edits included")
        try await model.restoreDeleted(deleted[0])
        XCTAssertEqual(folder.text("todo.md"), "- [x] milk\n- [ ] bread")
        XCTAssertEqual(model.file?.path, "todo.md")
        XCTAssertEqual(model.deletedFiles(), [])
    }

    func testARestoredFileWhoseNameIsTakenGetsRestoredInItsName() async throws {
        let model = await editedTodo()
        try await model.delete()
        let deleted = try XCTUnwrap(model.deletedFiles().first)
        // Meanwhile, a file with its name arrives (another device, through iCloud).
        folder.files["todo.md"] = Data("new".utf8)
        await model.refresh()
        try await model.restoreDeleted(deleted)
        XCTAssertEqual(model.file?.path, "todo (restored).md")
        XCTAssertEqual(folder.text("todo.md"), "new")
    }

    // MARK: Changes from elsewhere

    /// Lets the main actor handle a change reported by the folder, until `done`.
    private func waitUntil(_ done: () -> Bool) async {
        for _ in 0..<200 where !done() { await Task.yield() }
        XCTAssertTrue(done())
    }

    func testAChangeElsewhereShowsQuietlyWithoutUnsavedEdits() async {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("todo.md")
        let document = model.file?.document
        folder.changeElsewhere("todo.md", text: "- [x] milk")
        await waitUntil { document?.text == "- [x] milk" }
        XCTAssertNil(model.conflict)
        XCTAssertEqual(document?.status, .saved)
    }

    func testAChangeElsewhereWithUnsavedEditsAsksAndHoldsSaves() async {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("todo.md")
        model.file?.document?.edit("mine")
        folder.changeElsewhere("todo.md", text: "theirs")
        await waitUntil { model.conflict != nil }
        await model.flush()
        XCTAssertEqual(folder.text("todo.md"), "theirs", "nothing saved over it until the choice")

        model.useTheirs()
        XCTAssertEqual(model.file?.document?.text, "theirs")
        XCTAssertTrue(model.versions().contains { $0.version.reason == .discarded && $0.text == "mine" })
    }

    func testKeepingMineSavesItAndKeepsTheirsAsAVersion() async {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("todo.md")
        model.file?.document?.edit("mine")
        folder.changeElsewhere("todo.md", text: "theirs")
        await waitUntil { model.conflict != nil }
        await model.keepMine()
        XCTAssertNil(model.conflict)
        XCTAssertEqual(folder.text("todo.md"), "mine")
        XCTAssertTrue(model.versions().contains { $0.text == "theirs" })
    }

    func testTheOpenFileIsFollowedWhenMovedElsewhereWithItsUnsavedEdits() async {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("todo.md")
        model.file?.document?.edit("- [x] milk")
        folder.moveElsewhere("todo.md", to: "work/todo.md")
        await waitUntil { model.file?.path == "work/todo.md" }
        XCTAssertEqual(model.file?.document?.text, "- [x] milk")
        await model.flush()
        XCTAssertEqual(folder.text("work/todo.md"), "- [x] milk")
    }

    func testAFileDeletedElsewhereGoesToRecentlyDeleted() async {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("ideas.md")
        await model.openFile("todo.md")
        folder.moveElsewhere("todo.md", to: nil)
        await waitUntil { model.file?.path == "ideas.md" }
        XCTAssertEqual(model.deletedFiles().map(\.path), ["todo.md"])
    }
}
