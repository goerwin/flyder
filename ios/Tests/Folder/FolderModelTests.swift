import FlyderCore
import XCTest
@testable import FlyderMobile

@MainActor
final class FolderModelTests: XCTestCase {
    private let notes = URL(fileURLWithPath: "/iCloud/Notes")
    private var bookmarks: FakeBookmarks!
    private var memory: InMemoryFolderMemory!
    private var folders: [URL: InMemoryFolder] = [:]

    override func setUp() {
        bookmarks = FakeBookmarks()
        memory = InMemoryFolderMemory()
        folders = [notes: InMemoryFolder(["todo.md": "- [ ] milk", "work/plan.md": "# Plan"])]
    }

    private func makeModel() -> FolderModel {
        FolderModel(bookmarks: bookmarks, memory: memory, connect: { [folders] in folders[$0] ?? InMemoryFolder() }, autosavePause: {
            try await Task.sleep(for: .seconds(60))
        })
    }

    func testFirstLaunchShowsOnboarding() async {
        let model = makeModel()
        await model.launch()
        XCTAssertEqual(model.screen, .onboarding(message: nil))
    }

    func testAChosenFolderOpensAndComesBackOnTheNextLaunch() async {
        let model = makeModel()
        await model.choose(notes)
        XCTAssertEqual(model.screen, .folder(name: "Notes"))
        XCTAssertEqual(model.tree.map(\.name), ["work", "todo.md"])
        XCTAssertEqual(bookmarks.accessed, [notes])

        let relaunched = makeModel()
        await relaunched.launch()
        XCTAssertEqual(relaunched.screen, .folder(name: "Notes"))
    }

    func testAStaleBookmarkIsMadeAgain() async {
        memory.bookmark = FakeBookmarks.bookmark(notes.path, stale: true)
        await makeModel().launch()
        XCTAssertEqual(memory.bookmark, FakeBookmarks.bookmark(notes.path))
    }

    func testAGoneFolderShowsOnboardingWithAMessage() async {
        memory.bookmark = FakeBookmarks.bookmark(notes.path)
        bookmarks.gone = [notes.path]
        let unresolvable = makeModel()
        await unresolvable.launch()
        guard case .onboarding(let message?) = unresolvable.screen else { return XCTFail("\(unresolvable.screen)") }
        XCTAssertFalse(message.isEmpty)

        bookmarks.gone = []
        folders[notes]?.isMissing = true
        let unlistable = makeModel()
        await unlistable.launch()
        XCTAssertEqual(unlistable.screen, .onboarding(message: "“Notes” can't be found. Open it again."))
        XCTAssertNotNil(memory.bookmark, "kept, in case the folder comes back")
        XCTAssertEqual(bookmarks.accessed, [])
    }

    func testChoosingAnotherFolderStopsAccessToTheFirst() async {
        let other = URL(fileURLWithPath: "/iCloud/Other")
        folders[other] = InMemoryFolder(["a.md": "a"])
        let model = makeModel()
        await model.choose(notes)
        await model.choose(other)
        XCTAssertEqual(bookmarks.accessed, [other])
        XCTAssertEqual(memory.bookmark, FakeBookmarks.bookmark(other.path))
    }

    func testOpeningFiles() async {
        folders[notes]?.files["photo.png"] = Data([0x89, 0x50, 0, 0])
        let model = makeModel()
        await model.choose(notes)

        await model.openFile("work/plan.md")
        XCTAssertEqual(model.file?.path, "work/plan.md")
        XCTAssertEqual(model.file?.document?.text, "# Plan")
        await model.openFile("photo.png")
        XCTAssertEqual(model.file?.content, .unsupported)
        await model.openFile("gone.md")
        guard case .failed = model.file?.content else { return XCTFail("\(String(describing: model.file))") }
    }

    func testAFileOnlyInICloudShowsLoadingUntilItIsDownloaded() async {
        folders[notes]?.inCloud = ["todo.md"]
        let download = folders[notes]!.downloads
        let model = makeModel()
        await model.choose(notes)

        let opening = Task { await model.openFile("todo.md") }
        while model.file == nil { await Task.yield() }
        XCTAssertEqual(model.file?.content, .downloading)
        download.open()
        await opening.value
        XCTAssertEqual(model.file?.document?.text, "- [ ] milk")
    }

    func testEditsAreSavedBeforeAnotherFileOpensAndWhenFlushed() async {
        let model = makeModel()
        await model.choose(notes)
        await model.openFile("todo.md")
        model.file?.document?.edit("- [x] milk")
        await model.openFile("work/plan.md")
        XCTAssertEqual(folders[notes]?.text("todo.md"), "- [x] milk")

        model.file?.document?.edit("# Plans")
        await model.flush()
        XCTAssertEqual(folders[notes]?.text("work/plan.md"), "# Plans")
    }
}
