import XCTest
import FlyderCore

final class LineIndexTests: XCTestCase {
    func testLinesAndColumns() {
        let text = "one\ntwo\n\nfour"
        let index = LineIndex(text)
        XCTAssertEqual(index.lineCount, 4)
        XCTAssertEqual(index.line(at: 0), 1)
        XCTAssertEqual(index.line(at: 3), 1, "the newline belongs to its line")
        XCTAssertEqual(index.line(at: 4), 2)
        XCTAssertEqual(index.line(at: 8), 3)
        XCTAssertEqual(index.line(at: 13), 4, "the end of the text")
        XCTAssertEqual(index.column(at: 6, in: text as NSString), 3)
    }

    func testATrailingNewlineStartsAnEmptyLastLine() {
        XCTAssertEqual(LineIndex("a\n").lineCount, 2)
        XCTAssertEqual(LineIndex("").lineCount, 1)
    }

    func testColumnsCountCharactersNotUTF16() {
        let text = "😀é x\n"
        XCTAssertEqual(LineIndex(text).column(at: (("😀é " as NSString).length), in: text as NSString), 4)
    }

    func testCursorPositionText() {
        XCTAssertEqual(CursorPosition(line: 12, column: 5).description, "Ln 12, Col 5")
        XCTAssertEqual(CursorPosition(line: 1, column: 1, selected: 3).description, "Ln 1, Col 1 (3 selected)")
    }

    func testEditsMatchAFullRebuild() {
        var generator = SystemRandomNumberGenerator()
        let pieces = ["", "a", "\n", "ab\ncd", "\n\n", "é😀\n", "xyz"]
        let text = NSMutableString(string: "one\ntwo\n\nfour\n")
        var index = LineIndex(text)
        for _ in 0..<2000 {
            let location = Int.random(in: 0...text.length, using: &generator)
            let length = Int.random(in: 0...min(6, text.length - location), using: &generator)
            let inserted = pieces.randomElement(using: &generator)! as NSString
            text.replaceCharacters(in: NSRange(location: location, length: length), with: inserted as String)
            index.update(
                editedRange: NSRange(location: location, length: inserted.length),
                changeInLength: inserted.length - length, in: text
            )
            XCTAssertEqual(index.starts, LineIndex(text).starts, "after editing \(location)+\(length)")
            if index.starts != LineIndex(text).starts { return }
        }
    }
}
