import XCTest
@testable import FlyderCore

final class DisplayPathTests: XCTestCase {
    let home = "/Users/me"

    func testFilesInsideTheFolderShowTheirRelativePath() {
        XCTAssertEqual(DisplayPath.string(for: "/Users/me/notes/docs/a.md", folder: "/Users/me/notes", home: home), "docs/a.md")
        XCTAssertEqual(DisplayPath.string(for: "/Users/me/notes/a.md", folder: "/Users/me/notes/", home: home), "a.md")
    }

    func testFilesOutsideTheFolderShowTheirFullPath() {
        XCTAssertEqual(DisplayPath.string(for: "/Users/me/other/a.md", folder: "/Users/me/notes", home: home), "~/other/a.md")
        XCTAssertEqual(DisplayPath.string(for: "/tmp/a.md", folder: "/Users/me/notes", home: home), "/tmp/a.md")
    }

    func testASiblingFolderWithTheSamePrefixIsNotInside() {
        XCTAssertEqual(DisplayPath.string(for: "/Users/me/notes2/a.md", folder: "/Users/me/notes", home: home), "~/notes2/a.md")
    }

    func testLooseFilesShowTheirFullPath() {
        XCTAssertEqual(DisplayPath.string(for: "/Users/me/a.md", folder: nil, home: home), "~/a.md")
    }
}
