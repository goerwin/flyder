import XCTest
@testable import FlyderCore

final class WindowRouterTests: XCTestCase {
    let loose = UUID(), notes = UUID(), work = UUID(), workDocs = UUID()

    var windows: [WindowRouter.Candidate] {
        [
            .init(id: loose, folder: nil),
            .init(id: notes, folder: "/Users/me/notes"),
            .init(id: work, folder: "/Users/me/work"),
            .init(id: workDocs, folder: "/Users/me/work/docs")
        ]
    }

    func testFileGoesToTheDeepestFolderWindowContainingIt() {
        XCTAssertEqual(WindowRouter.window(forFile: "/Users/me/notes/a.md", in: windows, lastActive: loose), notes)
        XCTAssertEqual(WindowRouter.window(forFile: "/Users/me/work/docs/x/b.md", in: windows, lastActive: loose), workDocs)
    }

    func testFolderPrefixMustMatchWholeComponents() {
        XCTAssertEqual(WindowRouter.window(forFile: "/Users/me/notes-old/a.md", in: windows, lastActive: loose), loose)
    }

    func testFileOutsideAnyFolderGoesToLastActiveWindow() {
        XCTAssertEqual(WindowRouter.window(forFile: "/tmp/a.md", in: windows, lastActive: work), work)
    }

    func testUnknownLastActiveFallsBackToSomeWindowAndNoWindowsMeansNew() {
        XCTAssertEqual(WindowRouter.window(forFile: "/tmp/a.md", in: windows, lastActive: UUID()), workDocs)
        XCTAssertNil(WindowRouter.window(forFile: "/tmp/a.md", in: [], lastActive: nil))
    }

    func testFolderGoesToTheWindowShowingExactlyThatFolder() {
        XCTAssertEqual(WindowRouter.window(forFolder: "/Users/me/work", in: windows), work)
        XCTAssertNil(WindowRouter.window(forFolder: "/Users/me", in: windows))
    }
}
