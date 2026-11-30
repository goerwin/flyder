import XCTest
@testable import FlyderCore

final class FileTreeTests: XCTestCase {
    func testFoldersComeFirstAndNamesSortLikeFinder() {
        let tree = FileTree.build(files: ["note10.md", "b/x.md", "note2.md", "A/y.md", "a.md"])
        XCTAssertEqual(tree.map(\.name), ["A", "b", "a.md", "note2.md", "note10.md"])
    }

    func testNestedFilesKeepTheirRelativePaths() throws {
        let tree = FileTree.build(files: ["docs/notes/meeting.md", "docs/readme.md"])
        let docs = try XCTUnwrap(tree.first)
        XCTAssertEqual(docs.path, "docs")
        XCTAssertTrue(docs.isFolder)
        XCTAssertEqual(docs.children?.map(\.path), ["docs/notes", "docs/readme.md"])
        XCTAssertEqual(docs.children?.first?.children?.map(\.path), ["docs/notes/meeting.md"])
        XCTAssertFalse(try XCTUnwrap(docs.children?.last).isFolder)
    }

    func testListedEmptyFoldersAreFoldersAndNotIgnored() throws {
        let listed = FileTree.build(files: ["a.md"], folders: ["empty", "docs", "docs/drafts"])
        XCTAssertEqual(listed.map(\.name), ["docs", "empty", "a.md"])
        XCTAssertEqual(listed.first?.children?.map(\.path), ["docs/drafts"])
        let children = FileTree.children(listed: listed, onDisk: [
            DirectoryEntry(name: "a.md", isFolder: false), DirectoryEntry(name: "docs", isFolder: true), DirectoryEntry(name: "empty", isFolder: true)
        ], folder: "")
        XCTAssertEqual(children.filter(\.isIgnored), [])
        XCTAssertEqual(try XCTUnwrap(children.first { $0.name == "empty" }).children, [])
    }

    func testFilesOnDiskButNotListedAreAddedAsIgnored() {
        let listed = FileTree.build(files: ["docs/a.md", "z.md"])
        let children = FileTree.children(listed: listed, onDisk: [
            DirectoryEntry(name: "docs", isFolder: true), DirectoryEntry(name: "z.md", isFolder: false),
            DirectoryEntry(name: "build", isFolder: true), DirectoryEntry(name: ".env", isFolder: false),
            DirectoryEntry(name: ".git", isFolder: true), DirectoryEntry(name: ".DS_Store", isFolder: false)
        ], folder: "")
        XCTAssertEqual(children.map(\.name), ["build", "docs", ".env", "z.md"], "folders first, Finder order, no .git or .DS_Store")
        XCTAssertEqual(children.filter(\.isIgnored).map(\.name), ["build", ".env"])
        XCTAssertEqual(children[0].children, [], "an ignored folder's contents are read when it's expanded")
    }

    func testInsideAnIgnoredFolderEverythingIsIgnoredWithItsPath() {
        let children = FileTree.children(listed: [], onDisk: [DirectoryEntry(name: "out.js", isFolder: false)], folder: "build/js")
        XCTAssertEqual(children, [FileNode(name: "out.js", path: "build/js/out.js", children: nil, isIgnored: true)])
    }

    func testAncestorsListContainingFoldersOutermostFirst() {
        XCTAssertEqual(FileTree.ancestors(of: "a/b/c.md"), ["a", "a/b"])
        XCTAssertEqual(FileTree.ancestors(of: "c.md"), [])
    }

    func testDraggedItemsMoveIntoTheTargetFolderUnlessThatMakesNoSense() {
        XCTAssertEqual(FileTree.moveDestination(of: "a/b.md", into: "c"), "c/b.md")
        XCTAssertEqual(FileTree.moveDestination(of: "a/b.md", into: ""), "b.md", "the root folder")
        XCTAssertEqual(FileTree.moveDestination(of: "a", into: "ab"), "ab/a", "a sibling whose name starts the same")
        XCTAssertNil(FileTree.moveDestination(of: "a/b.md", into: "a"), "already there")
        XCTAssertNil(FileTree.moveDestination(of: "b.md", into: ""), "already at the root")
        XCTAssertNil(FileTree.moveDestination(of: "a", into: "a"), "into itself")
        XCTAssertNil(FileTree.moveDestination(of: "a", into: "a/x"), "into a folder inside itself")
    }
}
