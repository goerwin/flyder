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

    override func setUp() {
        bookmarks = FakeBookmarks()
        memory = InMemoryStateMemory()
        folders = [notes: InMemoryFolder(["todo.md": "- [ ] milk", "work/plan.md": "# Plan", "work/log.md": "log", "ideas.md": "x"])]
    }

    private func makeModel() -> FolderModel {
        FolderModel(bookmarks: bookmarks, memory: memory, connect: { [folders] in folders[$0] ?? InMemoryFolder() }, autosavePause: {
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
}
