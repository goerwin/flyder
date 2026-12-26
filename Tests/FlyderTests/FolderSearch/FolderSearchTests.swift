import XCTest
import FlyderCore
import OffscreenUI
@testable import Flyder

/// Cmd+Shift+F in a real window (F28), offscreen, used with the keyboard. What `rg` finds is
/// tested in FlyderCoreTests.
@MainActor
final class FolderSearchTests: XCTestCase {
    private struct FakeSearcher: ContentSearcher {
        func search(_ options: SearchOptions, in folder: String, unsaved: [String: String], limit: Int) async throws -> SearchResults {
            SearchResults(files: [
                FileMatches(path: "a.txt", matches: [LineMatch(line: 2, text: "buy milk", ranges: [4..<8])]),
                FileMatches(path: "b.txt", matches: [LineMatch(line: 1, text: "milk", ranges: [0..<4])])
            ])
        }
    }

    func testSpaceShowsTheResultAndKeepsTheKeyboardInTheList() throws {
        let fixture = try Fixture(self)
        let controller = WorkspaceWindowController(
            session: WindowSession(folder: fixture.folder), config: Config(), fileLister: FakeLister(), fileMatcher: FileFinder(),
            fileSystem: fixture.fileSystem, searcher: FakeSearcher(), store: fixture.store, unsavedFiles: fixture.unsavedFiles, history: fixture.history
        )
        defer { controller.discard() }
        _ = try fixture.write("one\nbuy milk", to: "a.txt")
        _ = try fixture.write("milk", to: "b.txt")
        let host = OffscreenWindow(using: controller.window!)
        let content = controller.window!.contentView!
        var editor: NSTextView? { content.allDescendants(of: NSTextView.self).first { $0.accessibilityLabel() == "Editor" } }

        controller.findInFolder(nil)
        host.type("milk")
        let results = content.allDescendants(of: NSOutlineView.self).first { $0.accessibilityLabel() == "Search results" }!
        XCTAssertTrue(host.wait { results.numberOfRows == 4 })

        host.press("down")
        host.press("space")
        XCTAssertEqual(editor?.string, "one\nbuy milk")
        XCTAssertEqual(editor?.selectedRange(), NSRange(location: 8, length: 4), "the match is selected")
        host.press("down")  // b.txt's own row
        host.press("space")
        XCTAssertEqual(editor?.string, "milk", "a file shows its first match")
        host.press("up")
        host.press("enter")
        XCTAssertEqual(editor?.string, "one\nbuy milk")
        XCTAssertTrue(host.firstResponder === editor, "Return moves to the editor")
    }
}
