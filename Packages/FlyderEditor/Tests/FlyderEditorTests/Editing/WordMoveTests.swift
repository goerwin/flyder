import XCTest
@testable import FlyderEditor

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

    func testPunctuationRunsAreStops() {
        // "see [link](url) x": like VS Code, brackets are stops of their own.
        XCTAssertEqual(stopsLeft("see [link](url) x"), [16, 14, 11, 9, 5, 4, 0])
        XCTAssertEqual(stopsRight("see [link](url) x"), [3, 5, 9, 11, 14, 15, 17])
    }

    func testDotsAndDashesSplitWordsButUnderscoresDoNot() {
        XCTAssertEqual(stopsLeft("a.b-c snake_case"), [6, 4, 3, 2, 1, 0])
    }

    func testLineBreaksAreStops() {
        // From a line start, the first stop is the end of the line above.
        XCTAssertEqual(stopsLeft("ab\n  cd"), [5, 3, 2, 0])
        XCTAssertEqual(stopsRight("ab  \ncd"), [2, 4, 5, 7])
    }

    func testEmojiAndAccentsMoveAsWholeCharacters() {
        XCTAssertEqual(stopsLeft("café 😀😀"), [5, 0])
    }
}
