import XCTest
@testable import FlyderEditor

/// Expected stops come from a transliteration of VS Code's cursorWordOperations.ts.
final class WordMoveTests: XCTestCase {
    /// Every stop when pressing Option+Left from the end (or Option+Right from the start).
    private func stopsLeft(_ text: String) -> [Int] {
        var stops: [Int] = [], offset = (text as NSString).length
        while offset > 0 { offset = WordMove.left(from: offset, in: text as NSString); stops.append(offset) }
        return stops
    }

    private func stopsRight(_ text: String) -> [Int] {
        var stops: [Int] = [], offset = 0, end = (text as NSString).length
        while offset < end { offset = WordMove.right(from: offset, in: text as NSString); stops.append(offset) }
        return stops
    }

    private func deleteLeft(_ text: String, at offset: Int) -> NSRange? { WordMove.deleteLeft(from: offset, in: text as NSString) }
    private func deleteRight(_ text: String, at offset: Int) -> NSRange? { WordMove.deleteRight(from: offset, in: text as NSString) }

    func testPunctuationRunsAreWordsButALoneSeparatorNextToAWordIsSkipped() {
        // ")" after "url" and "[" before "link" are skipped; "](" is a word of its own.
        XCTAssertEqual(stopsLeft("see [link](url) x"), [16, 11, 9, 5, 4, 0])
        XCTAssertEqual(stopsRight("see [link](url) x"), [3, 9, 11, 14, 15, 17])
        XCTAssertEqual(stopsLeft("x = obj.method();"), [14, 8, 4, 2, 0])
        XCTAssertEqual(stopsRight("x = obj.method();"), [1, 3, 7, 14, 17])
    }

    func testUnderscoresAreWordCharacters() {
        XCTAssertEqual(stopsLeft("a.b-c snake_case"), [6, 4, 2, 0])
        XCTAssertEqual(stopsRight("a.b-c snake_case"), [1, 3, 5, 16])
    }

    func testAtALineEdgeTheMoveContinuesOnTheNextLine() {
        // Option+Left from a line start lands on the start of the last word above, not the line end.
        XCTAssertEqual(stopsLeft("ab\n  cd"), [5, 3, 0])
        XCTAssertEqual(stopsRight("ab  \ncd"), [2, 4, 7])
        // An empty line is a stop of its own.
        XCTAssertEqual(stopsLeft("one\n\n  two three"), [11, 7, 5, 4, 0])
        XCTAssertEqual(stopsRight("one\n\n  two three"), [3, 4, 10, 16])
    }

    func testOnlySpacesAndTabsSeparateWords() {
        XCTAssertEqual(stopsLeft("a\u{00A0}b\tc"), [4, 0], "a no-break space is part of the word, like in VS Code")
    }

    func testEmojiAndAccentsMoveAsWholeCharacters() {
        XCTAssertEqual(stopsLeft("café 😀😀"), [5, 0])
        XCTAssertEqual(stopsRight("café 😀😀"), [4, 9])
    }

    func testDeletingBackwardTakesASpaceRunAloneOnlyWhenItHasTwoOrMore() {
        XCTAssertEqual(deleteLeft("foo   bar", at: 6), NSRange(location: 3, length: 3))
        XCTAssertEqual(deleteLeft("foo bar", at: 4), NSRange(location: 0, length: 4), "one space goes with the word")
        XCTAssertEqual(deleteLeft("foo.bar", at: 7), NSRange(location: 4, length: 3))
        XCTAssertEqual(deleteLeft("  x", at: 2), NSRange(location: 0, length: 2))
    }

    func testDeletingBackwardAtALineStartJoinsTheLines() {
        XCTAssertEqual(deleteLeft("ab\n  cd", at: 3), NSRange(location: 2, length: 1))
        XCTAssertEqual(deleteLeft("a\r\nb", at: 3), NSRange(location: 1, length: 2), "the whole line break")
        XCTAssertNil(deleteLeft("ab", at: 0))
    }

    func testDeletingForwardTakesSpacesAloneOrUpToTheWordEnd() {
        XCTAssertEqual(deleteRight("foo   bar", at: 3), NSRange(location: 3, length: 3))
        XCTAssertEqual(deleteRight("foo.bar", at: 0), NSRange(location: 0, length: 3), "no lone separator skip when deleting")
        XCTAssertEqual(deleteRight("a  ", at: 1), NSRange(location: 1, length: 2))
    }

    func testDeletingForwardAtALineEndJoinsTheNextLineUpToItsFirstWord() {
        XCTAssertEqual(deleteRight("ab\n  cd", at: 2), NSRange(location: 2, length: 3))
        XCTAssertEqual(deleteRight("ab\n\ncd", at: 2), NSRange(location: 2, length: 1))
        XCTAssertNil(deleteRight("ab", at: 2))
    }
}
