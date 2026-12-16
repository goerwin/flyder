import XCTest
@testable import FlyderEditor
import FlyderText

/// Editing commands as a person uses them: keys, or the menu items the app gives shortcuts to
/// (`choose`). Their edge cases are in Editing/ (LineEdits, LineMove, Newline...); these check
/// that each one reaches the editor, is one undo step and leaves the right selection.
@MainActor
final class EditingTests: XCTestCase {
    /// Like Cursor's tabSize: a tab is as wide as an indent, 2 spaces in Markdown and 4 elsewhere.
    func testATabIsDrawnAsWideAsAnIndent() {
        func caretX(_ marked: String, highlighting: Highlighting) -> CGFloat? { EditorDriver(marked, highlighting: highlighting).drawnCaret?.minX }
        XCTAssertEqual(caretX("\t|x", highlighting: .markdown), caretX("  |x", highlighting: .markdown))
        XCTAssertEqual(caretX("\t|x", highlighting: .plain), caretX("    |x", highlighting: .plain))
    }

    /// Deleting the 100th line narrows the line numbers while the edit is still being processed.
    func testDeletingALineThatNarrowsTheLineNumbers() {
        let lines = (1...100).map { "line \($0)" }.joined(separator: "\n")
        let lastLine = (lines as NSString).range(of: "line 100").location
        // Tall enough to show every line, and so the caret.
        let editor = EditorDriver(text: lines, head: lastLine, height: 2500, lineNumbers: true)
        editor.press("backspace")
        XCTAssertEqual(editor.state, lines.replacingOccurrences(of: "line 99\nline 100", with: "line 99|line 100"))
    }

    // MARK: Undo

    func testEachWordDeleteIsItsOwnUndoStep() {
        let editor = EditorDriver("foo(bar) baz|")
        editor.press("opt+backspace", times: 2)
        XCTAssertEqual(editor.text, "foo(bar")
        editor.undo()
        XCTAssertEqual(editor.text, "foo(bar) ")
    }

    func testReplacingAllTheTextIsOneUndoStep() {
        let editor = EditorDriver("old |text")
        editor.type("er")
        var changes = 0
        editor.engine.onTextChange = { changes += 1 }

        editor.engine.replaceAll(with: "restored\nversion")
        XCTAssertEqual(editor.state, "|restored\nversion")
        XCTAssertEqual(changes, 1)

        editor.undo()
        XCTAssertEqual(editor.text, "old ertext", "typing before it stays")
    }

    // MARK: Indentation

    func testTabIndentsSelectedLinesAndShiftTabOutdentsThem() {
        let editor = EditorDriver("^a\nb|")
        editor.press("tab")
        XCTAssertEqual(editor.text, "    a\n    b")
        editor.press("shift+tab")
        XCTAssertEqual(editor.text, "a\nb")
    }

    func testTabWithoutASelectionInsertsOneIndentationLevel() {
        let editor = EditorDriver("|a\nb")
        editor.press("tab")
        XCTAssertEqual(editor.state, "    |a\nb")
    }

    func testIndentAndOutdentFollowTheFilesIndentation() {
        let editor = EditorDriver("\tx\n|y")
        editor.choose(#selector(EditorActions.indentLines(_:)))
        XCTAssertEqual(editor.text, "\tx\n\ty")
        editor.choose(#selector(EditorActions.outdentLines(_:)))
        editor.choose(#selector(EditorActions.outdentLines(_:)))
        XCTAssertEqual(editor.text, "\tx\ny", "outdenting stops at the line start")
    }

    // MARK: Line commands

    func testLineCommands() {
        let editor = EditorDriver("one\ntw|o\nthree")
        editor.choose(#selector(EditorActions.deleteLine(_:)))
        XCTAssertEqual(editor.text, "one\nthree")
        editor.choose(#selector(EditorActions.copyLineDown(_:)))
        XCTAssertEqual(editor.text, "one\nthree\nthree")
        editor.choose(#selector(EditorActions.copyLineUp(_:)))
        XCTAssertEqual(editor.text, "one\nthree\nthree\nthree")
        editor.undo()
        XCTAssertEqual(editor.text, "one\nthree\nthree", "each command is one undo step")
    }

    // MARK: Copy and paste

    func testCopyWithNothingSelectedCopiesTheLineAndPastesItAbove() {
        let editor = EditorDriver("one\nt|wo")
        editor.choose(#selector(NSText.copy(_:)))
        editor.press("down")
        editor.choose(#selector(NSText.paste(_:)))
        XCTAssertEqual(editor.state, "one\ntwo\ntwo|", "the caret was at the end, past the last line")
        editor.undo()
        XCTAssertEqual(editor.text, "one\ntwo")
    }

    func testPastingACopiedLineKeepsTheCaretOnItsText() {
        let editor = EditorDriver("o|ne\ntwo")
        editor.choose(#selector(NSText.copy(_:)))
        editor.press("down")
        editor.choose(#selector(NSText.paste(_:)))
        XCTAssertEqual(editor.state, "one\none\nt|wo")
    }

    func testCopyingASelectionPastesItAtTheCaret() {
        let editor = EditorDriver("^on|e\ntwo")
        editor.choose(#selector(NSText.copy(_:)))
        editor.press("down")
        editor.choose(#selector(NSText.paste(_:)))
        XCTAssertEqual(editor.state, "one\ntwon|o")
    }

    func testCutAndCopyAreOnWithNothingSelected() {
        let editor = EditorDriver("o|ne")
        XCTAssertTrue(editor.isEnabled(#selector(NSText.copy(_:))))
        XCTAssertTrue(editor.isEnabled(#selector(NSText.cut(_:))))
    }

    func testCutWithNothingSelectedCutsTheLineAndPastesItAbove() {
        let editor = EditorDriver("one\nt|wo\nthree")
        editor.choose(#selector(NSText.cut(_:)))
        XCTAssertEqual(editor.state, "one\n|three")
        editor.choose(#selector(NSText.paste(_:)))
        XCTAssertEqual(editor.state, "one\ntwo\n|three")
        editor.undo()
        editor.undo()
        XCTAssertEqual(editor.text, "one\ntwo\nthree", "cutting is one undo step")
    }

    func testCuttingTheLastLineTakesTheLineBreakBeforeIt() {
        let editor = EditorDriver("one\nt|wo")
        editor.choose(#selector(NSText.cut(_:)))
        XCTAssertEqual(editor.text, "one")
        editor.choose(#selector(NSText.paste(_:)))
        XCTAssertEqual(editor.text, "two\none")
    }

    func testCuttingASelectionPastesItAtTheCaret() {
        let editor = EditorDriver("^on|e two")
        editor.choose(#selector(NSText.cut(_:)))
        editor.press("cmd+right")
        editor.choose(#selector(NSText.paste(_:)))
        XCTAssertEqual(editor.state, "e twoon|")
    }

    func testALineCommandRightAfterTypingIsAnUndoStepOfItsOwn() {
        let editor = EditorDriver("one\ntwo|")
        editor.type("x")
        editor.choose(#selector(EditorActions.deleteLine(_:)))
        editor.undo()
        XCTAssertEqual(editor.text, "one\ntwox")
    }

    func testSelectLineTakesTheNextLineEachTime() {
        let editor = EditorDriver("|one\ntwo\nthree")
        editor.choose(#selector(NSResponder.selectLine(_:)))
        editor.choose(#selector(NSResponder.selectLine(_:)))
        XCTAssertEqual(editor.state, "^one\ntwo\n|three")
    }

    func testInsertLineBelowAndAboveKeepTheIndentation() {
        let editor = EditorDriver("  - it|em\nend")
        editor.choose(#selector(EditorActions.insertLineBelow(_:)))
        editor.type("x")
        XCTAssertEqual(editor.text, "  - item\n  x\nend")
        editor.choose(#selector(EditorActions.insertLineAbove(_:)))
        editor.type("y")
        XCTAssertEqual(editor.text, "  - item\n  y\n  x\nend")
    }

    func testMoveLineMovesTheLineAndIsOneUndoStep() {
        let editor = EditorDriver("one\ntw|o\nthree\nfour")
        editor.choose(#selector(EditorActions.moveLineUp(_:)))
        XCTAssertEqual(editor.state, "tw|o\none\nthree\nfour")
        editor.choose(#selector(EditorActions.moveLineDown(_:)))
        editor.choose(#selector(EditorActions.moveLineDown(_:)))
        XCTAssertEqual(editor.text, "one\nthree\ntwo\nfour")
        editor.undo()
        XCTAssertEqual(editor.state, "one\ntw|o\nthree\nfour", "undo also puts the caret back")
        editor.redo()
        XCTAssertEqual(editor.state, "one\nthree\ntw|o\nfour", "and redo puts it after the move")
    }

    func testMoveLineMovesSelectedLinesTogetherAndKeepsTheSelection() {
        let editor = EditorDriver("one\n^two\nthree\n|four")
        editor.choose(#selector(EditorActions.moveLineDown(_:)))
        XCTAssertEqual(editor.state, "one\nfour\n^two\nthree|")
        editor.choose(#selector(EditorActions.moveLineUp(_:)), times: 3)
        XCTAssertEqual(editor.text, "two\nthree\none\nfour", "lines stop at the top")
        let upward = EditorDriver("one\n|two\nthr^ee\nfour")
        upward.choose(#selector(EditorActions.moveLineDown(_:)))
        XCTAssertEqual(upward.state, "one\nfour\n|two\nthr^ee", "the caret stays at the end it was on")
    }

    // MARK: Enter

    func testEnterContinuesMarkdownListsAndAnEmptyItemEndsThem() {
        let editor = EditorDriver("|", highlighting: .markdown)
        editor.type("- [x] one")
        editor.press("enter")
        editor.type("two")
        editor.press("enter", times: 2)
        editor.type("1. a")
        editor.press("enter")
        editor.type("b")
        editor.press("enter", times: 2)
        editor.type("x")
        XCTAssertEqual(editor.text, "- [x] one\n- [ ] two\n1. a\n2. b\nx")
        editor.choose(#selector(EditorActions.indentLines(_:)))
        XCTAssertEqual(editor.text, "- [x] one\n- [ ] two\n1. a\n2. b\n  x", "Markdown indents with 2 spaces")
    }

    // MARK: Cursor Undo / Redo

    func testCursorUndoAndRedoStepThroughEarlierCaretsNotEdits() {
        let editor = EditorDriver("|one two three")
        editor.press("opt+right", times: 2)
        editor.press("shift+end")
        editor.choose(#selector(EditorActions.cursorUndo(_:)))
        XCTAssertEqual(editor.state, "one two| three")
        editor.choose(#selector(EditorActions.cursorUndo(_:)))
        XCTAssertEqual(editor.state, "one| two three")
        editor.choose(#selector(EditorActions.cursorRedo(_:)), times: 2)
        XCTAssertEqual(editor.state, "one two^ three|")
        editor.type("X")
        editor.choose(#selector(EditorActions.cursorUndo(_:)))
        XCTAssertEqual(editor.state, "one two|X", "typing isn't a step, and the text stays")
    }

    func testSwapSelectionEndsLetsShiftExtendFromTheOtherEnd() {
        let editor = EditorDriver("one ^two| three")
        editor.choose(#selector(EditorActions.swapSelectionEnds(_:)))
        XCTAssertEqual(editor.state, "one |two^ three")
        editor.press("shift+left")
        XCTAssertEqual(editor.state, "one| two^ three")
        editor.choose(#selector(EditorActions.swapSelectionEnds(_:)))
        XCTAssertEqual(editor.state, "one^ two| three", "toggles back")
        editor.press("shift+right")
        XCTAssertEqual(editor.state, "one^ two |three")
    }
}
