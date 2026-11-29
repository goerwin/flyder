import XCTest
@testable import FlyderEditor

final class NewlineTests: XCTestCase {
    /// Presses Enter at `|` and returns the text with `|` at the new cursor.
    private func enter(_ marked: String, markdown: Bool = true) -> String {
        let cursor = (marked as NSString).range(of: "|")
        let text = (marked as NSString).replacingCharacters(in: cursor, with: "") as NSString
        let edit = Newline.edit(NSRange(location: cursor.location, length: 0), in: text, markdown: markdown)
        let result = text.replacingCharacters(in: edit.range, with: edit.text) as NSString
        return result.replacingCharacters(in: edit.selection, with: "|")
    }

    func testKeepsIndentation() {
        XCTAssertEqual(enter("  code|\nnext"), "  code\n  |\nnext")
        XCTAssertEqual(enter("\tx|"), "\tx\n\t|")
    }

    func testContinuesBulletsNumbersTasksAndQuotes() {
        XCTAssertEqual(enter("- one|"), "- one\n- |")
        XCTAssertEqual(enter("  * one|"), "  * one\n  * |")
        XCTAssertEqual(enter("9. nine|"), "9. nine\n10. |")
        XCTAssertEqual(enter("1) a|"), "1) a\n2) |")
        XCTAssertEqual(enter("- [x] done|"), "- [x] done\n- [ ] |")
        XCTAssertEqual(enter("> quote|"), "> quote\n> |")
    }

    func testSplitsAnItemInTheMiddle() {
        XCTAssertEqual(enter("- one| two"), "- one\n- | two")
    }

    func testEnterOnAnEmptyItemEndsTheList() {
        XCTAssertEqual(enter("- a\n- |\nb"), "- a\n|\nb")
        XCTAssertEqual(enter("- a\n  2. |"), "- a\n|")
        XCTAssertEqual(enter("- [ ] |"), "|")
    }

    func testOnlyInMarkdownAndOnlyAfterTheMarker() {
        XCTAssertEqual(enter("- one|", markdown: false), "- one\n|")
        XCTAssertEqual(enter("-| one"), "-\n| one")
        XCTAssertEqual(enter("-1 not a list|"), "-1 not a list\n|")
    }
}
