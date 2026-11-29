import XCTest
@testable import FlyderEditor

final class LineMoveTests: XCTestCase {
    /// Applies the move. "|" marks the cursor, "[...]" a selection.
    private func move(_ marked: String, _ direction: LineMove.Direction) -> String? {
        var text = marked
        let start = (text as NSString).range(of: marked.contains("[") ? "[" : "|").location
        text = text.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "|", with: "")
        let end = marked.contains("]") ? (text as NSString).range(of: "]").location : start
        text = text.replacingOccurrences(of: "]", with: "")
        guard let edit = LineMove.edit(moving: direction, selection: NSRange(location: start, length: end - start), in: text) else { return nil }
        let result = NSMutableString(string: text)
        result.replaceCharacters(in: edit.range, with: edit.text)
        if edit.selection.length == 0 {
            result.insert("|", at: edit.selection.location)
        } else {
            result.insert("]", at: NSMaxRange(edit.selection))
            result.insert("[", at: edit.selection.location)
        }
        return result as String
    }

    func testMovesTheCurrentLineAndKeepsTheCursorInIt() {
        XCTAssertEqual(move("one\ntw|o\nthree\n", .up), "tw|o\none\nthree\n")
        XCTAssertEqual(move("one\ntw|o\nthree\n", .down), "one\nthree\ntw|o\n")
    }

    func testMovesEveryLineTheSelectionTouches() {
        XCTAssertEqual(move("a\nb[b\nc]c\nd\n", .up), "b[b\nc]c\na\nd\n")
        XCTAssertEqual(move("a\nb[b\nc]c\nd\n", .down), "a\nd\nb[b\nc]c\n")
    }

    func testASelectionEndingAtALineStartDoesNotTakeThatLine() {
        XCTAssertEqual(move("a\n[b\n]c\n", .down), "a\nc\n[b\n]")
    }

    func testTheLastLineWithoutANewlineMovesUp() {
        XCTAssertEqual(move("one\ntw|o", .up), "tw|o\none")
    }

    func testALineMovesBelowTheLastLineWithoutANewline() {
        XCTAssertEqual(move("o|ne\ntwo", .down), "two\no|ne")
        XCTAssertEqual(move("a\n[b\n]c", .down), "a\nc\n[b]", "the selected newline is gone, so the selection stops at the end")
    }

    func testNothingMovesPastTheTopOrBottom() {
        XCTAssertNil(move("o|ne\ntwo\n", .up))
        XCTAssertNil(move("one\ntw|o", .down))
        XCTAssertNil(move("|", .down))
    }

    func testRangesAreUTF16() {
        XCTAssertEqual(move("😀 one\nt|wo\n", .up), "t|wo\n😀 one\n")
    }
}
