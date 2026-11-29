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

    private func partStops(_ text: String) -> (left: [Int], right: [Int]) {
        let string = text as NSString
        var left: [Int] = [], right: [Int] = [], offset = string.length
        while offset > 0 { offset = WordMove.partLeft(from: offset, in: string); left.append(offset) }
        while offset < string.length { offset = WordMove.partRight(from: offset, in: string); right.append(offset) }
        return (left, right)
    }

    private func word(_ text: String, at offset: Int) -> NSRange { WordMove.word(at: offset, in: text as NSString) }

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

    func testWordPartsStopAtCamelCaseSnakeCaseAndKebabCase() {
        XCTAssertEqual(partStops("fooBarBaz").left, [6, 3, 0])
        XCTAssertEqual(partStops("fooBarBaz").right, [3, 6, 9])
        XCTAssertEqual(partStops("snake_case_name").left, [11, 6, 0])
        XCTAssertEqual(partStops("snake_case_name").right, [5, 10, 15])
        XCTAssertEqual(partStops("kebab-case").left, [6, 5, 0])
        XCTAssertEqual(partStops("kebab-case").right, [5, 6, 10])
        // "-" is a separator, so word stops cover it, except next to other punctuation.
        XCTAssertEqual(partStops("a -( b").left, [5, 4, 3, 2, 1, 0])
        XCTAssertEqual(partStops("x(-y").right, [1, 2, 3, 4])
    }

    func testWordPartsSplitACapitalRunBeforeItsLastCapital() {
        XCTAssertEqual(partStops("parseHTTPResponse2").left, [9, 5, 0])
        XCTAssertEqual(partStops("getXML").right, [3, 6], "a run at the end stays whole")
    }

    func testWordPartsAlsoStopAtWordStartsAndEnds() {
        XCTAssertEqual(partStops("foo.barBaz(qux_y)").left, [16, 15, 11, 10, 7, 4, 3, 0])
        XCTAssertEqual(partStops("foo.barBaz(qux_y)").right, [3, 4, 7, 10, 11, 14, 16, 17])
        XCTAssertEqual(partStops("ab\ncdEf").left, [5, 3, 2, 0], "the line end is a stop")
        XCTAssertEqual(partStops("ab  cd").left, [4, 2, 0])
    }

    func testDeletingAWordPartTakesTheShortestRange() {
        XCTAssertEqual(WordMove.deletePartLeft(from: 9, in: "fooBarBaz"), NSRange(location: 6, length: 3))
        XCTAssertEqual(WordMove.deletePartLeft(from: 10, in: "snake_case"), NSRange(location: 6, length: 4))
        XCTAssertEqual(WordMove.deletePartLeft(from: 8, in: "fooBar  "), NSRange(location: 6, length: 2))
        XCTAssertEqual(WordMove.deletePartRight(from: 0, in: "snake_case"), NSRange(location: 0, length: 5))
        XCTAssertEqual(WordMove.deletePartRight(from: 3, in: "foo  bar"), NSRange(location: 3, length: 2))
        XCTAssertEqual(WordMove.deletePartRight(from: 2, in: "ab\ncd"), NSRange(location: 2, length: 1))
    }

    func testDoubleClickSelectsTheWordOrPunctuationRunOrSpacesUnderTheMouse() {
        XCTAssertEqual(word("foo.bar", at: 1), NSRange(location: 0, length: 3))
        XCTAssertEqual(word("foo.bar", at: 3), NSRange(location: 0, length: 3), "just past a word still takes it")
        XCTAssertEqual(word("foo.bar", at: 4), NSRange(location: 4, length: 3))
        XCTAssertEqual(word("a  (b)", at: 3), NSRange(location: 3, length: 1))
        XCTAssertEqual(word("a  ()", at: 4), NSRange(location: 3, length: 2))
        XCTAssertEqual(word("one   two", at: 4), NSRange(location: 3, length: 3), "between words, the spaces")
        XCTAssertEqual(word("  ", at: 1), NSRange(location: 0, length: 2))
    }
}
