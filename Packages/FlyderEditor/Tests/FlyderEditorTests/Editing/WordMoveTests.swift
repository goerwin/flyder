import XCTest
@testable import FlyderEditor

/// Cases VS Code's own tests (ported in Behavior/) don't cover. Expected values come from a
/// transliteration of VS Code's cursorWordOperations.ts.
final class WordMoveTests: XCTestCase {
    private func stopsLeft(_ text: String) -> [Int] {
        var stops: [Int] = [], offset = (text as NSString).length
        while offset > 0 { offset = WordMove.left(from: offset, in: text as NSString); stops.append(offset) }
        return stops
    }

    private func partStops(_ text: String) -> (left: [Int], right: [Int]) {
        let string = text as NSString
        var left: [Int] = [], right: [Int] = [], offset = string.length
        while offset > 0 { offset = WordMove.partLeft(from: offset, in: string); left.append(offset) }
        while offset < string.length { offset = WordMove.partRight(from: offset, in: string); right.append(offset) }
        return (left, right)
    }

    func testUnderscoresAreWordCharactersAndOnlySpacesAndTabsSeparateWords() {
        XCTAssertEqual(stopsLeft("a.b-c snake_case"), [6, 4, 2, 0])
        XCTAssertEqual(stopsLeft("a\u{00A0}b\tc"), [4, 0], "a no-break space is part of the word, like in VS Code")
    }

    func testWordDeletesAtALineEdgeTakeTheWholeLineBreak() {
        XCTAssertEqual(WordMove.deleteLeft(from: 3, in: "a\r\nb"), NSRange(location: 1, length: 2))
        XCTAssertEqual(WordMove.deleteRight(from: 2, in: "ab\n\ncd"), NSRange(location: 2, length: 1), "an empty next line stays")
    }

    func testWordPartsStopInsidePunctuationRunsAtADash() {
        // "-" is a separator, so word stops cover it, except next to other punctuation.
        XCTAssertEqual(partStops("a -( b").left, [5, 4, 3, 2, 1, 0])
        XCTAssertEqual(partStops("x(-y").right, [1, 2, 3, 4])
    }

    func testWordPartsStopAtWordStartsAfterSpaces() {
        XCTAssertEqual(partStops("ab  cd").left, [4, 2, 0])
    }

    func testDoubleClickBetweenWordsSelectsTheSpaces() {
        XCTAssertEqual(WordMove.word(at: 4, in: "one   two"), NSRange(location: 3, length: 3))
        XCTAssertEqual(WordMove.word(at: 1, in: "  "), NSRange(location: 0, length: 2))
    }
}
