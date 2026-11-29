import XCTest
@testable import FlyderEditor

/// Deleting with the keyboard, like VS Code on a Mac. "VS Code:" names the ported test.
@MainActor
final class DeletionTests: XCTestCase {
    private let lines = ["    \tMy First Line\t ", "\tMy Second Line", "    Third Line🐶", "", "1"].joined(separator: "\n")

    /// Presses `key` at (`line`, `column`) of `lines` and returns that line and the caret afterwards.
    private func press(_ key: String, at line: Int, _ column: Int) -> (String, Int) {
        let editor = EditorDriver(text: lines, head: position(lines, line, column))
        editor.press(key)
        let text = editor.text
        return (text.components(separatedBy: "\n")[line - 1], editor.caret - position(text, line, 1) + 1)
    }

    /// The places the caret was at after each press, until the text is empty, marked in the
    /// starting text (VS Code's deleteWord… - issue #832 tests). `rightward`: deleting forward
    /// from the start, where the place is how much is gone.
    private func stops(_ expected: String, pressing key: String, rightward: Bool = false) -> String {
        let text = Pipes.parse(expected).text, length = (text as NSString).length
        return EditorDriver.stops(
            in: text, from: rightward ? 0 : length, pressing: key,
            place: { rightward ? length - ($0.text as NSString).length : $0.caret }, done: { $0.text.isEmpty }
        )
    }

    // MARK: Words (Option+Delete, Option+Fn+Delete)

    func testOptionDeleteDeletesToTheWordStart() {
        XCTAssertEqual(press("opt+backspace", at: 3, 11).0, "    Line🐶")  // VS Code: deleteWordLeft for cursor at end of whitespace
        XCTAssertEqual(press("opt+backspace", at: 2, 11).0, "\tMy  Line")  // VS Code: deleteWordLeft for cursor just behind a word
        XCTAssertEqual(press("opt+backspace", at: 1, 12).0, "    \tMy st Line\t ")  // VS Code: deleteWordLeft for cursor inside of a word
        XCTAssertEqual(press("opt+backspace", at: 1, 1).0, lines.components(separatedBy: "\n")[0])  // VS Code: deleteWordLeft for cursor at beginning of document
        XCTAssertEqual(stops("|   |/* |Just |some |text |a|+= |3 |+|5 |*/|  ", pressing: "opt+backspace"), "|   |/* |Just |some |text |a|+= |3 |+|5 |*/|  ")  // VS Code: deleteWordLeft - issue #832
    }

    func testOptionDeleteAtALineStartJoinsTheLines() {
        // VS Code: deleteWordLeft - issue #24947, issue #3882 (2)
        for (text, expected) in [("{\n|}", "{}"), ("A line with text.\n|   And another one", "A line with text.   And another one")] {
            let editor = EditorDriver(text)
            editor.press("opt+backspace")
            XCTAssertEqual(editor.text, expected)
        }
    }

    func testOptionFnDeleteDeletesToTheWordEnd() {
        XCTAssertEqual(press("opt+delete", at: 3, 1).0, "Third Line🐶")  // VS Code: deleteWordRight for cursor at beggining of whitespace
        XCTAssertEqual(press("opt+delete", at: 2, 5).0, "\tMy  Line")  // VS Code: deleteWordRight for cursor just before a word
        XCTAssertEqual(press("opt+delete", at: 1, 11).0, "    \tMy Fi Line\t ")  // VS Code: deleteWordRight for cursor inside of a word
        XCTAssertEqual(press("opt+delete", at: 5, 2).0, "1")  // VS Code: deleteWordRight for cursor at end of document
        let expected = "   |/*| |Just| |some| |text| |a|+=| |3| |+|5|-|3| |*/|  |"
        XCTAssertEqual(stops(expected, pressing: "opt+delete", rightward: true), expected)  // VS Code: deleteWordRight - issue #832
    }

    func testOptionFnDeleteAtALineEndJoinsTheNextLineUpToItsFirstWord() {
        // VS Code: deleteWordRight - issue #3882, issue #3882 (1)
        for (text, expected) in [("public void Add( int x,|\n                 int y )", "public void Add( int x,int y )"),
                                 ("A line with text.|\n   And another one", "A line with text.And another one")] {
            let editor = EditorDriver(text)
            editor.press("opt+delete")
            XCTAssertEqual(editor.text, expected)
        }
    }

    func testWordDeletesTakeTheSelectionWhenThereIsOne() {
        // VS Code: deleteWordLeft / deleteWordRight for non-empty selection
        for key in ["opt+backspace", "opt+delete"] {
            let editor = EditorDriver(text: lines, anchor: position(lines, 3, 7), head: position(lines, 3, 9))
            editor.press(key)
            XCTAssertEqual(editor.text.components(separatedBy: "\n")[2], "    Thd Line🐶", key)
            XCTAssertEqual(editor.caret, position(lines, 3, 7), key)
        }
    }

    // MARK: Word parts (Ctrl+Option+Delete, Ctrl+Option+Fn+Delete)

    func testCtrlOptionDeleteDeletesWordParts() {
        // VS Code: deleteWordPartLeft - basic
        let left = "|   |/*| |Just| |some| |text| |a|+=| |3| |+|5|-|3| |*/|  |this|Is|A|Camel|Case|Var|  |this_|is_|a_|snake_|case_|var| |THIS_|IS_|CAPS_|SNAKE| |this_|IS|Mixed|Use"
        XCTAssertEqual(stops(left, pressing: "ctrl+opt+backspace"), left)
        // VS Code: deleteWordPartRight - basic
        let right = "   |/*| |Just| |some| |text| |a|+=| |3| |+|5|-|3| |*/|  |this|Is|A|Camel|Case|Var|  |this|_is|_a|_snake|_case|_var| |THIS|_IS|_CAPS|_SNAKE| |this|_IS|Mixed|Use|"
        XCTAssertEqual(stops(right, pressing: "ctrl+opt+delete", rightward: true), right)
    }

    // MARK: Line edges (Cmd+Delete, Cmd+Fn+Delete)

    func testCmdDeleteDeletesToTheLineStartAndThenJoinsTheLines() {
        let editor = EditorDriver("one two\nthre|e four")
        editor.press("cmd+backspace")
        XCTAssertEqual(editor.state, "one two\n|e four")
        editor.press("cmd+backspace")
        XCTAssertEqual(editor.state, "one two|e four")
    }

    func testCmdFnDeleteDeletesToTheLineEndAndThenJoinsTheLines() {
        let editor = EditorDriver("one t|wo\nthree")
        editor.press("cmd+delete")
        XCTAssertEqual(editor.state, "one t|\nthree")
        editor.press("cmd+delete")
        XCTAssertEqual(editor.state, "one t|three")
    }

    // MARK: Characters

    func testBackspaceDeletesAnEmojiWithItsModifier() {
        // VS Code: issue #99629: Emoji modifiers in text treated separately when using backspace
        let editor = EditorDriver("\u{1F476}\u{1F3FE}|")
        editor.press("backspace")
        XCTAssertEqual(editor.text, "")
    }
}
