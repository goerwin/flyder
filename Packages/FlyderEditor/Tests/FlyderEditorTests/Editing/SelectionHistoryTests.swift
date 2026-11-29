import XCTest
@testable import FlyderEditor

final class SelectionHistoryTests: XCTestCase {
    private func caret(_ offset: Int) -> NSRange { NSRange(location: offset, length: 0) }

    func testUndoAndRedoStepThroughEarlierPlaces() {
        var history = SelectionHistory()
        history.record(caret(0))
        history.record(caret(3))
        XCTAssertEqual(history.undo(from: caret(7)), caret(3))
        XCTAssertEqual(history.undo(from: caret(3)), caret(0))
        XCTAssertNil(history.undo(from: caret(0)))
        XCTAssertEqual(history.redo(from: caret(0)), caret(3))
        XCTAssertEqual(history.redo(from: caret(3)), caret(7))
        XCTAssertNil(history.redo(from: caret(7)))
    }

    func testMovingSomewhereNewForgetsThePlacesAhead() {
        var history = SelectionHistory()
        history.record(caret(0))
        _ = history.undo(from: caret(5))
        history.record(caret(0))
        XCTAssertNil(history.redo(from: caret(9)))
    }

    func testTheSamePlaceTwiceInARowIsOneStep() {
        var history = SelectionHistory()
        history.record(caret(2))
        history.record(caret(2))
        XCTAssertEqual(history.undo(from: caret(4)), caret(2))
        XCTAssertNil(history.undo(from: caret(2)))
    }

    func testOnlyTheLatestPlacesAreKept() {
        var history = SelectionHistory()
        for offset in 0...SelectionHistory.limit { history.record(caret(offset)) }
        var oldest: NSRange?
        while let previous = history.undo(from: caret(999)) { oldest = previous }
        XCTAssertEqual(oldest, caret(1))
    }
}
