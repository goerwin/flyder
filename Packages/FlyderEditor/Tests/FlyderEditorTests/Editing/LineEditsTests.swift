import XCTest
@testable import FlyderEditor

final class LineEditsTests: XCTestCase {
    /// Applies `edit` and returns the new text and selection.
    private func apply(_ edit: TextEdit?, to text: String) -> (String, NSRange)? {
        guard let edit else { return nil }
        return ((text as NSString).replacingCharacters(in: edit.range, with: edit.text), edit.selection)
    }

    private func range(_ location: Int, _ length: Int = 0) -> NSRange { NSRange(location: location, length: length) }

    private func indentation(_ text: String, defaultSize: Int = 2) -> Indentation {
        LineEdits.indentation(in: text as NSString, defaultSize: defaultSize)
    }

    func testIndentationFollowsTheFile() {
        XCTAssertEqual(indentation("a\n\tb\n\t\tc").unit, "\t")
        XCTAssertEqual(indentation("- a\n    - b\n        - c\n    - d").unit, "    ", "4-space steps")
        XCTAssertEqual(indentation("a\n  b\n    c\n\td").unit, "  ", "mostly spaces")
        XCTAssertEqual(indentation("1. a\n   b\n").unit, "   ", "ordered list content")
        XCTAssertEqual(indentation("a\n    b\nc\n  d").unit, "  ", "a tie picks the smaller step")
    }

    func testIndentationOfAFlatFileUsesTheDefault() {
        XCTAssertEqual(indentation("plain\n\nlines", defaultSize: 2).unit, "  ")
        XCTAssertEqual(indentation("", defaultSize: 4).unit, "    ")
    }

    func testIndentationOnlyReadsTheFirstLines() {
        let text = String(repeating: "x\n", count: 3) + "\ty\n"
        XCTAssertEqual(LineEdits.indentation(in: text as NSString, defaultSize: 2, lineLimit: 3).unit, "  ")
    }

    func testIndentKeepsTheSelectionOnTheSameText() {
        let text = "one\ntwo\n\nfour"
        // "ne\ntwo\n\nfou" is selected: lines 1-4 indent, except the empty one.
        let (result, selection) = apply(LineEdits.indent(range(1, 11), in: text, unit: "  "), to: text)!
        XCTAssertEqual(result, "  one\n  two\n\n  four")
        XCTAssertEqual((result as NSString).substring(with: selection), "ne\n  two\n\n  fou")
    }

    func testIndentOfWholeLinesKeepsTheIndentationSelected() {
        let text = "a\nb\n"
        let (result, selection) = apply(LineEdits.indent(range(0, 4), in: text, unit: "\t"), to: text)!
        XCTAssertEqual(result, "\ta\n\tb\n")
        XCTAssertEqual(selection, range(0, 6))
    }

    func testIndentWithACursorMovesItWithTheText() {
        let (result, selection) = apply(LineEdits.indent(range(0), in: "x", unit: "  "), to: "x")!
        XCTAssertEqual(result, "  x")
        XCTAssertEqual(selection, range(2))
    }

    func testOutdentRemovesOneLevel() {
        let text = "\ta\n      b\n c\nd"
        let (result, selection) = apply(LineEdits.outdent(range(0, (text as NSString).length), in: text, tabWidth: 4), to: text)!
        XCTAssertEqual(result, "a\n  b\nc\nd")
        XCTAssertEqual(selection, range(0, (result as NSString).length))
        XCTAssertNil(LineEdits.outdent(range(0), in: "d", tabWidth: 4), "nothing to outdent")
    }

    func testOutdentNeverMovesTheCursorBeforeTheLineStart() {
        let text = "x\n    y"
        let (_, selection) = apply(LineEdits.outdent(range(4), in: text, tabWidth: 4), to: text)!
        XCTAssertEqual(selection, range(2))
    }

    func testDeleteLine() {
        XCTAssertEqual(apply(LineEdits.delete(range(5), in: "one\ntwo\nthree"), to: "one\ntwo\nthree")?.0, "one\nthree")
        let (last, cursor) = apply(LineEdits.delete(range(9), in: "one\ntwo\nthree"), to: "one\ntwo\nthree")!
        XCTAssertEqual(last, "one\ntwo", "the last line takes the newline before it")
        XCTAssertEqual(cursor, range(7))
        XCTAssertEqual(apply(LineEdits.delete(range(0), in: "only"), to: "only")?.0, "")
    }

    func testCopyLineDownAndUp() {
        let (down, downSelection) = apply(LineEdits.copy(range(1), in: "ab\ncd", down: true), to: "ab\ncd")!
        XCTAssertEqual(down, "ab\nab\ncd")
        XCTAssertEqual(downSelection, range(4), "the cursor moves to the copy")
        let (last, _) = apply(LineEdits.copy(range(4), in: "ab\ncd", down: true), to: "ab\ncd")!
        XCTAssertEqual(last, "ab\ncd\ncd")
        let (up, upSelection) = apply(LineEdits.copy(range(4), in: "ab\ncd", down: false), to: "ab\ncd")!
        XCTAssertEqual(up, "ab\ncd\ncd")
        XCTAssertEqual(upSelection, range(4))
    }

    func testSelectLineGrowsLineByLine() {
        let text = "one\ntwo\nthree"
        let first = LineEdits.selectLine(range(1), in: text)
        XCTAssertEqual(first, range(0, 4))
        XCTAssertEqual(LineEdits.selectLine(first, in: text), range(0, 8))
    }

    func testInsertLineKeepsIndentation() {
        let text = "  - a\nb"
        let (below, belowCursor) = apply(LineEdits.insertLine(range(3), in: text, below: true), to: text)!
        XCTAssertEqual(below, "  - a\n  \nb")
        XCTAssertEqual(belowCursor, range(8))
        let (above, aboveCursor) = apply(LineEdits.insertLine(range(3), in: text, below: false), to: text)!
        XCTAssertEqual(above, "  \n  - a\nb")
        XCTAssertEqual(aboveCursor, range(2))
    }
}
