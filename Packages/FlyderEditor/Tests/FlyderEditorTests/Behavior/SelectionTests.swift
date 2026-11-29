import XCTest
@testable import FlyderEditor

/// Selecting with the keyboard and the mouse, like VS Code on a Mac. `state` marks where the
/// caret is drawn (`|`) and the other end (`^`). "VS Code:" names the ported test.
@MainActor
final class SelectionTests: XCTestCase {
    private let lines = ["    \tMy First Line\t ", "\tMy Second Line", "    Third Line🐶", "", "1"].joined(separator: "\n")

    // MARK: Keyboard

    func testShiftMovesTheCaretEndAndTheCaretIsDrawnThere() {
        let editor = EditorDriver("one two|")
        editor.press("opt+shift+left")
        XCTAssertEqual(editor.state, "one |two^")
        editor.press("shift+right")
        XCTAssertEqual(editor.state, "one t|wo^", "the moving end moves, so the selection shrinks")
    }

    func testShiftHomeAndShiftEndSelectToTheLineEdges() {
        let editor = EditorDriver("one\n    two| three")
        editor.press("shift+home")
        XCTAssertEqual(editor.state, "one\n    |two^ three")
        editor.press("shift+end")
        XCTAssertEqual(editor.state, "one\n    two^ three|")
    }

    func testOptionShiftLeftSelectsByTheSameStopsAsOptionLeft() {
        // VS Code: cursorWordLeftSelect - issue #74369
        let stops = EditorDriver.stops(in: "this.is.a.test", from: 14, pressing: "opt+shift+left", place: { $0.selection.location }, done: { $0.selection.location == 0 })
        XCTAssertEqual(stops, "|this.|is.|a.|test")
    }

    func testOptionShiftMovesSelectWithTheAnchorWhereTheyStarted() {
        // VS Code: cursorWordLeft - with selection, cursorWordRight - selection
        var editor = EditorDriver(text: lines, head: position(lines, 5, 2))
        editor.press("opt+shift+left")
        XCTAssertEqual(editor.state, EditorDriver.mark(lines, anchor: position(lines, 5, 2), head: position(lines, 5, 1)))
        editor = EditorDriver(text: lines, head: 0)
        editor.press("opt+shift+right")
        XCTAssertEqual(editor.state, EditorDriver.mark(lines, anchor: 0, head: position(lines, 1, 8)))
    }

    func testShiftRightCrossesAWrapPointInOneStep() {
        // VS Code: issue #105730: move right should always skip wrap point
        let text = "asdfghjkl, asdfghjkl, asdfghjkl, \nasdfghjkl,"
        let editor = EditorDriver(text: text, head: 21, wrapColumns: 24)
        editor.press("shift+right", times: 2)
        XCTAssertEqual(editor.selection, NSRange(location: 21, length: 2))
    }

    func testTheSelectionIsDrawnOnlyBehindTheTextWhileTheAppIsInactive() {
        // macOS drew its own gray blocks, the editor's width, over the text then. (Tests run
        // in an app that's never active.)
        let editor = EditorDriver("|one\ntwo")
        editor.choose(#selector(NSText.selectAll(_:)))
        XCTAssertGreaterThan(editor.selectionShare, 0)
        let drawn = editor.drawing().bounds { $0.alpha > 0 }
        XCTAssertLessThan(drawn?.maxX ?? 0, 100)
    }

    // MARK: Mouse

    func testDraggingSelectsWithTheCaretAtTheMouse() {
        let editor = EditorDriver("one two")
        editor.click(at: 7, dragTo: 0)
        XCTAssertEqual(editor.state, "|one two^")
    }

    func testDoubleClickSelectsAWord() {
        // VS Code: issue #33788: Wrong cursor position when double click to select a word
        let editor = EditorDriver("Just some text")
        editor.click(at: 7, count: 2, dragTo: 7)
        XCTAssertEqual(editor.state, "Just ^some| text")
        // VS Code: issue #12887: Double-click highlighting separating white space
        let spaced = EditorDriver("abc def")
        spaced.click(at: 4, count: 2)
        XCTAssertEqual(spaced.state, "abc ^def|")
        // Not "foo.bar" whole, as macOS does.
        let dotted = EditorDriver("foo.bar")
        dotted.click(on: 5, count: 2)
        XCTAssertEqual(dotted.state, "foo.^bar|")
        dotted.click(at: 3, count: 2)
        XCTAssertEqual(dotted.state, "^foo|.bar", "just past a word still takes it")
    }

    func testDoubleClickSelectsPunctuationAloneOrAsARun() {
        // VS Code: Double-click on punctuation should select the character, not adjacent space
        let text = "// a b c 1 2 3 ~ ! @ # $ % ^ & * ( ) _ + \\ /"
        let editor = EditorDriver(text: text, head: 0)
        for (column, selected) in [(20, NSRange(location: 19, length: 1)), (22, NSRange(location: 21, length: 1)), (18, NSRange(location: 17, length: 1)),
                                   (1, NSRange(location: 0, length: 2)), (2, NSRange(location: 0, length: 2)), (42, NSRange(location: 41, length: 1))] {
            editor.click(at: column - 1, count: 2)
            XCTAssertEqual(editor.selection, selected, "column \(column)")
        }
    }

    func testDoubleClickAfterPunctuationAtALineEndSelectsNothing() {
        // VS Code: issue #7100: Mouse word selection is strange when non-word character is at the end of line
        let text = ["before.a", "before", "hello:", "there:", "this is strange:", "here", "it", "is"].joined(separator: "\n")
        let editor = EditorDriver(text: text, head: 0)
        editor.click(at: position(text, 3, 7), count: 2)
        XCTAssertEqual(editor.selection, NSRange(location: position(text, 3, 7), length: 0))
        editor.click(at: position(text, 3, 7), count: 2, dragTo: position(text, 4, 7))
        XCTAssertEqual(editor.selection, NSRange(location: position(text, 3, 7), length: 7))
    }

    func testDraggingADoubleClickKeepsItsWordAndTakesWholeWords() {
        let text = "see foo.bar](x)  getHTTPResponse_now"
        let editor = EditorDriver(text: text, head: 0)
        editor.click(on: 9, count: 2, dragTo: 26)
        XCTAssertEqual(editor.state, "see foo.^bar](x)  getHTTPResponse_now|")
        editor.click(on: 9, count: 2, dragTo: 1)
        XCTAssertEqual(editor.state, "|see foo.bar^](x)  getHTTPResponse_now")
    }

    func testTripleClickSelectsTheLineWithItsLineBreak() {
        let editor = EditorDriver("one\ntwo three\nfour")
        editor.click(on: 6, count: 3)
        XCTAssertEqual(editor.selection, NSRange(location: 4, length: 10))
    }
}
