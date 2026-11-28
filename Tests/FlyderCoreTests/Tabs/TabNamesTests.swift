import XCTest
import FlyderCore

final class TabNamesTests: XCTestCase {
    func testUniqueNamesGetNoHint() {
        XCTAssertEqual(TabNames.hints(for: ["/w/a.md", "/w/b.md", nil]), [nil, nil, nil])
    }

    func testSameNamesShowTheirParentFolder() {
        XCTAssertEqual(TabNames.hints(for: ["/w/a/notes.md", "/w/b/notes.md", "/w/c.md"]), ["a", "b", nil])
    }

    func testParentsAreAddedUntilTheyDiffer() {
        XCTAssertEqual(
            TabNames.hints(for: ["/x/docs/notes.md", "/y/docs/notes.md", "/y/other/notes.md"]),
            ["x/docs", "y/docs", "other"]
        )
    }
}
