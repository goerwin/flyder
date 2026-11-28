import XCTest
@testable import FlyderCore

final class OpenRequestTests: XCTestCase {
    func testRelativeTildeAndAbsolutePathsResolveInOrder() throws {
        let request = try OpenRequest.resolve(
            arguments: ["notes", "./notes/../notes/a.md", "~/b.txt", "/tmp/c.md"],
            currentDirectory: "/Users/me",
            exists: { _ in true }
        )
        XCTAssertEqual(request.paths, [
            "/Users/me/notes",
            "/Users/me/notes/a.md",
            NSString(string: "~/b.txt").expandingTildeInPath,
            "/tmp/c.md"
        ])
    }

    func testMissingPathsAreAllReported() {
        XCTAssertThrowsError(try OpenRequest.resolve(
            arguments: ["a.md", "b.md", "c.md"],
            currentDirectory: "/x",
            exists: { $0 == "/x/b.md" }
        )) {
            XCTAssertEqual($0 as? OpenRequest.Failure, .missingPaths(["/x/a.md", "/x/c.md"]))
        }
    }

    func testNoArgumentsIsAnEmptyRequest() throws {
        XCTAssertEqual(try OpenRequest.resolve(arguments: [], currentDirectory: "/x", exists: { _ in false }).paths, [])
    }
}
