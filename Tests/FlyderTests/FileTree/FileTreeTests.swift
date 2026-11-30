import XCTest
import FlyderCore
@testable import Flyder

/// The sidebar's file tree (F25, F29), used with the keyboard and mouse like Cursor and VS Code.
@MainActor
final class FileTreeTests: XCTestCase {
    private let project = ["README.md", "docs/notes/meeting.md", "src/main.swift", "build/out.md", ".gitignore", ".env", ".DS_Store", ".git/HEAD"]

    private func tree(_ files: [String]? = nil, expanded: [String] = [], height: CGFloat = 400) throws -> FileTreeDriver {
        try FileTreeDriver(self, files: files ?? project, ignored: ["build", ".env"], expanded: expanded, height: height)
    }

    // MARK: What it shows

    func testFoldersComeFirstAndIgnoredFilesShowMutedButNotGitOrDSStore() throws {
        let tree = try tree()
        XCTAssertEqual(tree.rows, ["build", "docs", "src", ".env", ".gitignore", "README.md"])
        XCTAssertEqual(tree.muted, ["build", ".env"])
        tree.click("build")
        XCTAssertEqual(tree.muted, ["build", "out.md", ".env"], "an ignored folder's files are muted too")
    }

    func testEmptyFoldersAreNotMuted() throws {
        let tree = try tree(["drafts/", "README.md"])
        XCTAssertEqual(tree.rows, ["drafts", "README.md"])
        XCTAssertEqual(tree.muted, [])
    }

    func testVoiceOverReadsWhetherARowIsAFolderOrAFile() throws {
        let tree = try tree()
        XCTAssertEqual(tree.spoken("docs"), ["Folder", "docs"])
        XCTAssertEqual(tree.spoken("README.md"), ["File", "README.md"])
    }

    func testHoveringARowShowsItsFullPath() throws {
        let tree = try tree()
        let folder = (tree.fixture.folder as NSString).lastPathComponent
        XCTAssertTrue(tree.toolTip(of: "README.md")?.hasSuffix("\(folder)/README.md") == true, tree.toolTip(of: "README.md") ?? "none")
    }

    // MARK: Following the active file

    func testTheActiveFileIsHighlightedWithItsFoldersOpen() throws {
        let tree = try tree()
        tree.controller.reveal(tree.fixture.path("docs/notes/meeting.md"))
        XCTAssertEqual(tree.rows, ["build", "docs", "notes", "meeting.md", "src", ".env", ".gitignore", "README.md"])
        XCTAssertEqual(tree.selected, "meeting.md")
        XCTAssertEqual(Set(tree.controller.state.expanded), ["docs", "docs/notes"], "saved in the session")
    }

    func testTheActiveFileIsScrolledIntoView() throws {
        let tree = try tree((1...60).map { "file-\($0 + 10).md" }, height: 300)
        tree.controller.reveal(tree.fixture.path("file-70.md"))
        XCTAssertTrue(tree.isVisible("file-70.md"))
    }

    func testAnIgnoredActiveFileIsRevealedToo() throws {
        let tree = try tree()
        tree.controller.reveal(tree.fixture.path("build/out.md"))
        XCTAssertEqual(tree.selected, "out.md")
    }

    func testAFolderTheUserCollapsedStaysCollapsedUntilAnotherFileInItIsActive() throws {
        let tree = try tree()
        tree.controller.reveal(tree.fixture.path("src/main.swift"))
        tree.click("src")
        XCTAssertFalse(tree.rows.contains("main.swift"))
        tree.reload()
        tree.controller.reveal(tree.fixture.path("src/main.swift"))
        XCTAssertFalse(tree.rows.contains("main.swift"), "the same active file again")
        tree.controller.reveal(tree.fixture.path("README.md"))
        tree.controller.reveal(tree.fixture.path("src/main.swift"))
        XCTAssertEqual(tree.selected, "main.swift", "switching back to it opens the folder")
    }

    func testTheActiveFileIsShownAgainWhenItsFolderComesBack() throws {
        // Like checking out a branch without the folder, then back.
        let tree = try tree()
        tree.controller.reveal(tree.fixture.path("docs/notes/meeting.md"))
        try FileManager.default.removeItem(atPath: tree.fixture.path("docs"))
        tree.reload()
        XCTAssertFalse(tree.rows.contains("docs"))
        try tree.fixture.write("", to: "docs/notes/meeting.md")
        tree.reload()
        XCTAssertEqual(tree.selected, "meeting.md")
    }

    func testAFileActiveWhileTheSidebarWasHiddenIsShownWhenItOpens() throws {
        let tree = try tree()
        tree.controller.toggle()
        tree.controller.reveal(tree.fixture.path("docs/notes/meeting.md"))
        tree.controller.toggle()
        XCTAssertTrue(tree.host.wait { tree.selected == "meeting.md" })
    }

    // MARK: Mouse

    func testClickingAFilePreviewsItAndKeepsTheKeyboardInTheTree() throws {
        let tree = try tree()
        tree.click("README.md")
        XCTAssertEqual(tree.opened.map(\.path), ["README.md"])
        XCTAssertEqual(tree.opened.last?.preview, true)
        XCTAssertEqual(tree.selected, "README.md")
        XCTAssertTrue(tree.hasKeyboard)
        tree.click("README.md", count: 2)
        XCTAssertEqual(tree.opened.last?.preview, false, "a double-click opens it for good")
    }

    func testClickingAFolderOpensAndClosesIt() throws {
        let tree = try tree()
        tree.click("src")
        XCTAssertTrue(tree.rows.contains("main.swift"))
        XCTAssertEqual(tree.controller.state.expanded, ["src"])
        tree.click("src")
        XCTAssertFalse(tree.rows.contains("main.swift"))
        XCTAssertEqual(tree.controller.state.expanded, [])
    }

    func testEveryFastClickOnAFolderTogglesIt() throws {
        let tree = try tree()
        for count in 1...4 {
            let wasOpen = tree.rows.contains("main.swift")
            tree.click("src", count: count)
            XCTAssertEqual(tree.rows.contains("main.swift"), wasOpen != (count % 2 == 1), "\(count) fast clicks")
        }
    }

    // MARK: Keyboard

    func testLeftAndRightMoveThroughFoldersLikeVSCode() throws {
        let tree = try tree()
        tree.controller.reveal(tree.fixture.path("docs/notes/meeting.md"))
        tree.select("meeting.md")
        tree.press("left")
        XCTAssertEqual(tree.selected, "notes", "Left on a file selects its folder")
        tree.press("left")
        XCTAssertEqual(tree.selected, "notes")
        XCTAssertFalse(tree.rows.contains("meeting.md"), "a second Left closes it")
        tree.press("left")
        XCTAssertEqual(tree.selected, "docs", "Left on a closed folder selects its parent")
        tree.press("right")
        XCTAssertEqual(tree.selected, "notes", "Right on an open folder selects its first child")
        tree.press("right")
        XCTAssertTrue(tree.rows.contains("meeting.md"), "Right on a closed folder opens it")
    }

    func testPageDownAndUpMoveTheSelectionAPage() throws {
        let tree = try tree((1...40).map { "file-\($0 + 10).md" }, height: 300)
        tree.select("file-11.md")
        tree.press("pagedown")
        let page = try XCTUnwrap(tree.rows.firstIndex(of: tree.selected ?? ""))
        XCTAssertGreaterThan(page, 5)
        XCTAssertTrue(tree.isVisible(tree.selected!))
        tree.press("pageup")
        XCTAssertEqual(tree.selected, "file-11.md")
    }

    func testSpacePreviewsAndCmdDownOpensForGood() throws {
        let tree = try tree()
        tree.select("README.md")
        tree.press("space")
        XCTAssertEqual(tree.opened.last?.path, "README.md")
        XCTAssertEqual(tree.opened.last?.preview, true)
        XCTAssertTrue(tree.hasKeyboard, "the keyboard stays in the tree")
        tree.select(".gitignore")
        tree.press("cmd+down")
        XCTAssertEqual(tree.opened.last?.path, ".gitignore")
        XCTAssertEqual(tree.opened.last?.preview, false)
    }

    func testAReloadKeepsTheRowPickedWithTheKeyboard() throws {
        let tree = try tree()
        tree.controller.reveal(tree.fixture.path("README.md"))
        tree.select("src")
        try tree.fixture.write("", to: "added.md")
        tree.reload()
        XCTAssertTrue(tree.rows.contains("added.md"))
        XCTAssertEqual(tree.selected, "src", "not the active file")
    }

    // MARK: Renaming in place

    func testReturnRenamesInTheRowWithTheNameBeforeTheExtensionSelected() throws {
        let tree = try tree(project + ["src/other.swift"], expanded: ["src"])
        tree.select("main.swift")
        tree.press("enter")
        XCTAssertEqual(tree.editedName?.selectedRange, NSRange(location: 0, length: 4))
        tree.type("zz")
        tree.press("enter")
        XCTAssertTrue(FileManager.default.fileExists(atPath: tree.fixture.path("src/zz.swift")))
        XCTAssertEqual(tree.moves.map(\.to), ["src/zz.swift"], "open tabs follow it")
        XCTAssertTrue(tree.host.wait { (tree.rows.firstIndex(of: "zz.swift") ?? 0) > tree.rows.firstIndex(of: "other.swift")! }, "listed again, after other.swift")
        XCTAssertEqual(tree.selected, "zz.swift", "selected in its new place")
        XCTAssertTrue(tree.hasKeyboard, "the keyboard goes back to the tree")
    }

    func testEscapeCancelsTheRename() throws {
        let tree = try tree(expanded: ["src"])
        tree.select("main.swift")
        tree.press("enter")
        tree.type("zzz")
        tree.press("escape")
        XCTAssertTrue(FileManager.default.fileExists(atPath: tree.fixture.path("src/main.swift")))
        XCTAssertTrue(tree.rows.contains("main.swift"))
        XCTAssertTrue(tree.moves.isEmpty)
    }
}
