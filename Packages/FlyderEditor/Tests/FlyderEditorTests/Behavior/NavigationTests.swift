import XCTest
@testable import FlyderEditor

/// Moving the caret with the keyboard, like VS Code on a Mac. "VS Code:" names the test of
/// VS Code's own suite a case is ported from, with its expected places unchanged.
@MainActor
final class NavigationTests: XCTestCase {
    /// VS Code's cursor.test.ts text.
    private let lines = ["    \tMy First Line\t ", "\tMy Second Line", "    Third Line🐶", "", "1"].joined(separator: "\n")

    private func assertStops(_ expected: String, from start: Int? = nil, to end: Int? = nil, pressing key: String, wrapColumns: Int? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let text = Pipes.parse(expected).text
        let length = (text as NSString).length
        let leftward = key.hasSuffix("left")
        let stops = EditorDriver.stops(in: text, from: start ?? (leftward ? length : 0), to: end ?? (leftward ? 0 : length), pressing: key, wrapColumns: wrapColumns)
        XCTAssertEqual(stops, expected, file: file, line: line)
    }

    // MARK: Words (Option+Left/Right)

    func testOptionLeftStopsAtWordStarts() {
        assertStops(["|    \t|My |First |Line\t ", "|\t|My |Second |Line", "|    |Third |Line🐶", "|", "|1"].joined(separator: "\n"), pressing: "opt+left")  // VS Code: cursorWordLeft - simple
        assertStops("|   |/* |Just |some   |more   |text |a|+= |3 |+|5-|3 |+ |7 |*/  ", pressing: "opt+left")  // VS Code: cursorWordLeft - issue #832
        assertStops("|deep.|object.|property", pressing: "opt+left")  // VS Code: cursorWordLeft - issue #48046
        assertStops("|/* |これはテストです |/*", pressing: "opt+left")  // VS Code: cursorWordLeft - Does not recognize words
    }

    func testOptionRightStopsAtWordEnds() {
        assertStops(["    \tMy| First| Line|\t |", "\tMy| Second| Line|", "    Third| Line🐶|", "|", "1|"].joined(separator: "\n"), pressing: "opt+right")  // VS Code: cursorWordRight - simple
        assertStops("   /*| Just| some|   more|   text| a|+=| 3| +5|-3| +| 7| */|  |", pressing: "opt+right")  // VS Code: cursorWordRight - issue #832
        assertStops("console|.log|(err|)|", pressing: "opt+right")  // VS Code: cursorWordRight - issue #41199
        assertStops("/*| これはテストです|/*|", pressing: "opt+right")  // VS Code: cursorWordRight - Does not recognize words
    }

    // MARK: Word parts (Ctrl+Option+Left/Right)

    func testCtrlOptionLeftStopsAtWordParts() {
        assertStops([
            "|start| |line|",
            "|this|Is|A|Camel|Case|Var|  |this_|is_|a_|snake_|case_|var| |THIS_|IS_|CAPS_|SNAKE| |this_|IS|Mixed|Use|",
            "|end| |line",
        ].joined(separator: "\n"), pressing: "ctrl+opt+left")  // VS Code: cursorWordPartLeft - basic
        assertStops("|myvar| |=| |'|demonstration|     |of| |selection| |with| |space|'", pressing: "ctrl+opt+left")  // VS Code: cursorWordPartLeft - issue #53899: whitespace
        assertStops("|myvar| |=| |'|demonstration_____|of| |selection| |with| |space|'", pressing: "ctrl+opt+left")  // VS Code: cursorWordPartLeft - issue #53899: underscores
        assertStops("|foo_|bar", pressing: "ctrl+opt+left")  // VS Code: issue #93239 - cursorWordPartLeft
    }

    func testCtrlOptionRightStopsAtWordParts() {
        assertStops([
            "start| |line|",
            "|this|Is|A|Camel|Case|Var|  |this|_is|_a|_snake|_case|_var| |THIS|_IS|_CAPS|_SNAKE| |this|_IS|Mixed|Use|",
            "|end| |line|",
        ].joined(separator: "\n"), pressing: "ctrl+opt+right")  // VS Code: cursorWordPartRight - basic
        assertStops("myvar| |=| |'|demonstration|     |of| |selection| |with| |space|'|", pressing: "ctrl+opt+right")  // VS Code: cursorWordPartRight - issue #53899: whitespace
        assertStops("myvar| |=| |'|demonstration|_____of| |selection| |with| |space|'|", pressing: "ctrl+opt+right")  // VS Code: cursorWordPartRight - issue #53899: underscores
        assertStops([";| |--| |1|", "|;|        |--| |2|", "|;|    |#|3|", "|;|   |#|4|"].joined(separator: "\n"), pressing: "ctrl+opt+right")  // VS Code: cursorWordPartRight - issue #53899: second case
        assertStops("foo|_bar|", pressing: "ctrl+opt+right")  // VS Code: issue #93239 - cursorWordPartRight
    }

    // MARK: Line edges (Cmd+Left/Right, Home/End)

    func testCmdLeftGoesToTheFirstNonBlankCharacterThenTheLineStart() {
        // VS Code: move to beginning of line
        let editor = EditorDriver(text: lines, head: 0)
        editor.press("cmd+left")
        XCTAssertEqual(editor.caret, position(lines, 1, 6))
        editor.press("home")
        XCTAssertEqual(editor.caret, 0)
    }

    func testCmdRightGoesToTheLineEndAndStaysThere() {
        // VS Code: move to end of line
        let editor = EditorDriver(text: lines, head: 0)
        editor.press("cmd+right")
        XCTAssertEqual(editor.caret, position(lines, 1, 21))
        editor.press("end")
        XCTAssertEqual(editor.caret, position(lines, 1, 21))
    }

    func testOnAWrappedLineCmdRightGoesToTheEndOfTheVisualLineFirst() {
        // Like VS Code's cursorEnd; the caret stays drawn on the line it ends (not the next one).
        let editor = EditorDriver("|  one two three four five six seven", wrapColumns: 16)
        let firstLine = editor.drawnCaret!.minY
        editor.press("cmd+right")
        XCTAssertEqual(editor.caret, 16)
        XCTAssertEqual(editor.drawnCaret?.minY, firstLine)
        XCTAssertGreaterThan(editor.drawnCaret!.minX, 100)
        editor.press("cmd+right")
        XCTAssertEqual(editor.state, "  one two three four five six seven|")
    }

    func testOnAWrappedLineCmdLeftGoesToTheVisualLineStartThenTheFirstNonBlankThenTheLineStart() {
        // Like VS Code's cursorHome.
        let editor = EditorDriver("  one two three four five six seven|", wrapColumns: 16)
        editor.press("cmd+left")
        XCTAssertEqual(editor.caret, 30)
        editor.press("cmd+left")
        XCTAssertEqual(editor.caret, 2)
        editor.press("cmd+left")
        XCTAssertEqual(editor.caret, 0)
    }

    func testTheCaretStaysInViewAtTheEndOfSpacesThatHangPastTheEdge() {
        let editor = EditorDriver("|trailing spaces" + String(repeating: " ", count: 80), width: 400)
        editor.press("cmd+right")
        XCTAssertEqual(editor.caret, 95)
        XCTAssertLessThanOrEqual(editor.drawnCaret?.maxX ?? .infinity, 400)
    }

    // MARK: Characters and wrap points

    func testLeftAndRightMoveByWholeCharacters() {
        // VS Code: grapheme breaking
        let text = ["abcabc", "a\u{303}a\u{303}a\u{303}a\u{303}a\u{303}a\u{303}", "\u{8FBB}\u{E0100}\u{8FBB}\u{E0100}\u{8FBB}\u{E0100}", "\u{BAA}\u{BC1}"].joined(separator: "\n")
        for (line, next) in [(2, 3), (3, 4), (4, 3)] {
            let editor = EditorDriver(text: text, head: position(text, line, 1))
            editor.press("right")
            XCTAssertEqual(editor.caret, position(text, line, next))
            editor.press("left")
            XCTAssertEqual(editor.caret, position(text, line, 1))
        }
    }

    func testRightAndLeftTakeOneStepAtAWrapPoint() {
        // VS Code: issue #36740: wordwrap creates an extra step / character at the wrapping point
        let text = "Lorem ipsum dolor sit amet consectetur adipiscing elit"
        let editor = EditorDriver(text: text, head: 6, wrapColumns: 16)
        for expected in 7...13 {
            editor.press("right")
            XCTAssertEqual(editor.caret, expected)
        }
        editor.press("left")
        XCTAssertEqual(editor.caret, 12)
        editor.press("left")
        XCTAssertEqual(editor.caret, 11)
    }

    func testRightOntoAWrapPointDrawsTheCaretAtTheNextLineStart() {
        // VS Code: move right normalizes the cursor to the next wrapped line
        let editor = EditorDriver("|text edit", wrapColumns: 5)
        let lineStart = editor.drawnCaret!
        editor.press("right", times: 5)
        XCTAssertEqual(editor.caret, 5)
        XCTAssertEqual(editor.drawnCaret?.minX, lineStart.minX)
        XCTAssertGreaterThan(editor.drawnCaret!.minY, lineStart.minY)
    }

    // MARK: Pages (scrolling to keep the caret in view is checked e2e: it needs the screen)

    private let manyLines = (0..<300).map { "line \($0)" }.joined(separator: "\n")

    func testPageDownAndUpMoveTheCaretByAPage() {
        let editor = EditorDriver(text: manyLines, head: 0)
        editor.press("pagedown")
        XCTAssertGreaterThan(editor.caret, 100)
        editor.press("pageup")
        XCTAssertEqual(editor.caret, 0)
        editor.press("shift+pagedown")
        XCTAssertEqual(editor.selection.location, 0)
        XCTAssertGreaterThan(editor.selection.length, 100)
    }

    // MARK: Up/Down

    func testUpAndDownKeepTheLineEnd() {
        // VS Code: move up and down with end of lines starting from a long one
        let editor = EditorDriver(text: lines, head: 0)
        editor.press("cmd+right")
        for line in 2...5 {
            editor.press("down")
            XCTAssertEqual(editor.caret, position(lines, line, (lines.components(separatedBy: "\n")[line - 1] as NSString).length + 1))
        }
        editor.press("up", times: 4)
        XCTAssertEqual(editor.caret, position(lines, 1, 21))
    }

    func testUpAndDownKeepTheColumnAcrossShorterLines() {
        let editor = EditorDriver("0123456789ab|cdef\nab\n0123456789abcdef")
        editor.press("down", times: 2)
        XCTAssertEqual(editor.state, "0123456789abcdef\nab\n0123456789ab|cdef")
    }

    func testUpAndDownKeepTheColumnAcrossWideCharacters() {
        // VS Code: grapheme breaking
        let text = ["abcabc", "a\u{303}a\u{303}a\u{303}a\u{303}a\u{303}a\u{303}", "\u{8FBB}\u{E0100}\u{8FBB}\u{E0100}\u{8FBB}\u{E0100}", "\u{BAA}\u{BC1}"].joined(separator: "\n")
        let editor = EditorDriver(text: text, head: position(text, 1, 3))
        for (key, line, column) in [("down", 2, 5), ("down", 3, 4), ("up", 2, 5), ("up", 1, 3)] {
            editor.press(key)
            XCTAssertEqual(editor.caret, position(text, line, column), "\(key) to line \(line)")
        }
    }

    func testUpOnTheFirstLineGoesToItsStartButDownComesBackToTheColumn() {
        // VS Code: issue #44465: cursor position not correct when move
        let editor = EditorDriver(text: lines, head: position(lines, 1, 5))
        for (key, line, column) in [("up", 1, 1), ("down", 2, 2), ("up", 1, 5), ("up", 1, 1), ("up", 1, 1), ("down", 2, 1)] {
            editor.press(key)
            XCTAssertEqual(editor.caret, position(lines, line, column), "\(key) to (\(line), \(column))")
        }
    }
}
