import XCTest
@testable import FlyderCore

final class FileTreeTests: XCTestCase {
    func testFoldersComeFirstAndNamesSortLikeFinder() {
        let tree = FileTree.build(from: ["note10.md", "b/x.md", "note2.md", "A/y.md", "a.md"])
        XCTAssertEqual(tree.map(\.name), ["A", "b", "a.md", "note2.md", "note10.md"])
    }

    func testNestedFilesKeepTheirRelativePaths() throws {
        let tree = FileTree.build(from: ["docs/notes/meeting.md", "docs/readme.md"])
        let docs = try XCTUnwrap(tree.first)
        XCTAssertEqual(docs.path, "docs")
        XCTAssertTrue(docs.isFolder)
        XCTAssertEqual(docs.children?.map(\.path), ["docs/notes", "docs/readme.md"])
        XCTAssertEqual(docs.children?.first?.children?.map(\.path), ["docs/notes/meeting.md"])
        XCTAssertFalse(try XCTUnwrap(docs.children?.last).isFolder)
    }

    func testAncestorsListContainingFoldersOutermostFirst() {
        XCTAssertEqual(FileTree.ancestors(of: "a/b/c.md"), ["a", "a/b"])
        XCTAssertEqual(FileTree.ancestors(of: "c.md"), [])
    }
}
