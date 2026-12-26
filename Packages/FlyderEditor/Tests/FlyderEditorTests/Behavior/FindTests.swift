import XCTest
@testable import FlyderEditor
import FlyderText
import OffscreenUI

/// Finding and replacing in the editor (F21), like VS Code. `state` shows the selected match.
@MainActor
final class FindTests: XCTestCase {
    private func status(_ editor: EditorDriver) -> String {
        let status = editor.engine.findStatus
        return "\(status.current.map(String.init) ?? "-")/\(status.count)"
    }

    // MARK: Searching while typing the query

    func testTypingAQuerySelectsTheFirstMatchFromTheCursor() {
        let editor = EditorDriver("cat |dog cat cow")
        editor.engine.find(FindQuery(text: "c"), jump: true)
        XCTAssertEqual(editor.state, "cat dog ^c|at cow")
        editor.engine.find(FindQuery(text: "co"), jump: true)
        XCTAssertEqual(editor.state, "cat dog cat ^co|w")
        editor.engine.find(FindQuery(text: "c"), jump: true)
        XCTAssertEqual(editor.state, "cat dog ^c|at cow", "a shorter query searches from where the cursor was again")
        XCTAssertEqual(status(editor), "2/3")
        editor.engine.find(FindQuery(text: "cat d"), jump: true)
        XCTAssertEqual(editor.state, "^cat d|og cat cow", "none after the cursor: from the start")
    }

    func testAQueryWithoutMatchesLeavesTheCursor() {
        let editor = EditorDriver("one| two")
        editor.engine.find(FindQuery(text: "x"), jump: true)
        XCTAssertEqual(editor.state, "one| two")
        XCTAssertEqual(editor.engine.findStatus, FindStatus())
        editor.engine.find(FindQuery(text: "(", regex: true), jump: true)
        XCTAssertTrue(editor.engine.findStatus.isInvalid)
    }

    // MARK: Moving between matches

    func testNextAndPreviousGoAroundTheEnds() {
        let editor = EditorDriver("a1 a|2 a3")
        editor.engine.find(FindQuery(text: "a"), jump: false)
        XCTAssertEqual(status(editor), "-/3", "nothing is selected yet")
        editor.engine.selectMatch(.next)
        XCTAssertEqual(editor.state, "a1 a2 ^a|3")
        editor.engine.selectMatch(.next)
        XCTAssertEqual(editor.state, "^a|1 a2 a3")
        editor.engine.selectMatch(.previous)
        XCTAssertEqual(editor.state, "a1 a2 ^a|3")
        XCTAssertEqual(status(editor), "3/3")
    }

    func testPreviousFromBetweenMatches() {
        let editor = EditorDriver("a1 a2| a3")
        editor.engine.find(FindQuery(text: "a"), jump: false)
        editor.engine.selectMatch(.previous)
        XCTAssertEqual(editor.state, "a1 ^a|2 a3")
    }

    func testMovingTheCursorByHandLeavesTheCurrentMatch() {
        let editor = EditorDriver("|a b a")
        editor.engine.find(FindQuery(text: "a"), jump: true)
        XCTAssertEqual(status(editor), "1/2")
        editor.press("right")
        XCTAssertEqual(status(editor), "-/2")
    }

    // MARK: Editing during a search

    func testMatchesFollowEdits() {
        let editor = EditorDriver("|cat cat")
        editor.engine.find(FindQuery(text: "cat"), jump: false)
        editor.type("a ")
        editor.engine.selectMatch(.next)
        XCTAssertEqual(editor.state, "a ^cat| cat", "right after typing")
        editor.press("backspace")
        XCTAssertTrue(editor.wait { self.status(editor) == "-/1" })
        editor.type("cat")
        XCTAssertTrue(editor.wait { self.status(editor) == "-/2" }, "new matches are found")
    }

    // MARK: Replacing

    func testReplaceSelectsTheMatchFirstThenReplacesAndMovesOn() {
        let editor = EditorDriver("cat |dog cat cat")
        editor.engine.find(FindQuery(text: "cat"), jump: false)
        editor.engine.replaceMatch(with: "cow")
        XCTAssertEqual(editor.state, "cat dog ^cat| cat")
        editor.engine.replaceMatch(with: "cow")
        XCTAssertEqual(editor.state, "cat dog cow ^cat|")
        editor.undo()
        XCTAssertEqual(editor.text, "cat dog cat cat")
    }

    func testReplacingWithTextThatMatchesDoesNotReplaceItAgain() {
        let editor = EditorDriver("|cat cat")
        editor.engine.find(FindQuery(text: "cat"), jump: true)
        editor.engine.replaceMatch(with: "cat cat")
        XCTAssertEqual(editor.state, "cat cat ^cat|")
    }

    func testReplacingEmptyMatchesMovesAlong() {
        let editor = EditorDriver("|ab b")
        editor.engine.find(FindQuery(text: "(?=b)", regex: true), jump: true)
        editor.engine.replaceMatch(with: "x")
        editor.engine.replaceMatch(with: "x")
        XCTAssertEqual(editor.text, "axb xb", "not twice before the same letter")
    }

    func testReplaceAllIsOneUndoStepAndKeepsTheCursor() {
        let editor = EditorDriver("cat Cat dog|")
        var changes = 0
        editor.engine.onTextChange = { changes += 1 }
        editor.engine.find(FindQuery(text: "(c)at", regex: true), jump: false)
        XCTAssertEqual(editor.engine.replaceAllMatches(with: "$1ow"), 2)
        XCTAssertEqual(editor.state, "cow Cow dog|")
        XCTAssertEqual(changes, 1, "the file becomes unsaved")
        XCTAssertEqual(editor.engine.findStatus.count, 0)
        editor.undo()
        XCTAssertEqual(editor.state, "cat Cat dog|")
    }

    func testReplaceAllGoesPastTheMatchesShown() {
        let count = FindSession.limit + 5
        let editor = EditorDriver(text: String(repeating: "a\n", count: count), head: 0)
        editor.engine.find(FindQuery(text: "a"), jump: false)
        XCTAssertEqual(editor.engine.findStatus, FindStatus(count: FindSession.limit, isLimited: true))
        XCTAssertEqual(editor.engine.replaceAllMatches(with: "b"), count)
        XCTAssertFalse(editor.text.contains("a"))
    }

    // MARK: Drawing

    /// How strong the highlight is a bit after the start of a line, from 0 to 255. It's drawn on a
    /// clear background: less see-through means stronger.
    private func highlight(_ editor: EditorDriver, line: Int, firstLine: NSRect) -> Int {
        let point = NSPoint(x: firstLine.midX + 12, y: firstLine.midY + firstLine.height * CGFloat(line))
        return Int(editor.drawing().pixel(at: point).alpha)
    }

    func testMatchesAreHighlightedAndTheCurrentOneStandsOut() {
        let editor = EditorDriver("|          \n          \n          ")
        let caret = editor.drawnCaret!
        XCTAssertEqual(highlight(editor, line: 1, firstLine: caret), 0)
        editor.engine.find(FindQuery(text: "     "), jump: true)
        XCTAssertGreaterThan(highlight(editor, line: 1, firstLine: caret), 20)
        XCTAssertGreaterThan(highlight(editor, line: 0, firstLine: caret), highlight(editor, line: 1, firstLine: caret) + 20)
        editor.engine.find(nil, jump: false)
        XCTAssertEqual(highlight(editor, line: 1, firstLine: caret), 0)
    }

    func testHighlightsMoveWithTheTextWhileTyping() {
        let editor = EditorDriver("|\n          ")
        let caret = editor.drawnCaret!
        editor.engine.find(FindQuery(text: "     "), jump: false)
        editor.type("aaaaaaaaaaaa")
        XCTAssertGreaterThan(highlight(editor, line: 1, firstLine: caret), 20, "before it searches again")
    }
}
