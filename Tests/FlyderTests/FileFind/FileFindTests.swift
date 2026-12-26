import XCTest
import FlyderCore
import OffscreenUI
@testable import Flyder

/// Cmd+F and Cmd+Option+F in a real window (F21), offscreen, used with the keyboard and the mouse.
@MainActor
final class FileFindTests: XCTestCase {
    private var fixture: Fixture!
    private var controller: WorkspaceWindowController!
    private var host: OffscreenWindow!

    /// Opens a window with `text` in a file and the keyboard in its editor.
    private func open(_ text: String) throws {
        fixture = try Fixture(self)
        controller = WorkspaceWindowController(
            session: WindowSession(folder: fixture.folder), config: Config(), fileLister: FakeLister(), fileMatcher: FileFinder(),
            fileSystem: fixture.fileSystem, searcher: NoSearcher(), store: fixture.store, unsavedFiles: fixture.unsavedFiles, history: fixture.history
        )
        addTeardownBlock { [controller] in controller?.discard() }
        try controller.open(path: fixture.write(text, to: "a.txt"))
        host = OffscreenWindow(using: controller.window!)
    }

    private var content: NSView { controller.window!.contentView! }
    private var editor: NSTextView { content.allDescendants(of: NSTextView.self).first { $0.accessibilityLabel() == "Editor" }! }
    private var bar: FindBarView? { content.firstDescendant(of: FindBarView.self) }
    private var selected: NSRange { editor.selectedRange() }

    /// The labels the bar shows, like the match count.
    private var shown: String? {
        bar?.allDescendants(of: NSTextField.self).first { !$0.isEditable && !$0.stringValue.isEmpty }?.stringValue
    }

    /// A button by its tooltip or VoiceOver name.
    private func button(_ label: String) -> FlatButton {
        bar!.allDescendants(of: FlatButton.self).first { $0.accessibilityLabel() == label && !$0.isHiddenOrHasHiddenAncestor }!
    }

    private func click(_ label: String) { host.click(button(label)) }

    /// The color of a button's background.
    private func background(_ label: String) -> Pixel {
        host.drawing(of: button(label)).pixel(at: NSPoint(x: 5, y: 5))
    }

    func testFindingWhileTypingAndMovingWithReturn() throws {
        try open("Milk, milkman, milk")
        controller.findInFile(nil)
        host.type("milk")
        XCTAssertEqual(shown, "1 of 3")
        host.press("enter")
        XCTAssertEqual(selected, NSRange(location: 6, length: 4))
        host.press("shift+enter")
        host.press("shift+enter")
        XCTAssertEqual(shown, "3 of 3")
        click("Match Whole Word")
        XCTAssertEqual(shown, "2 of 2")
        click("Match Case")
        XCTAssertEqual(shown, "1 of 1")
        host.type("x")
        XCTAssertEqual(shown, "No results", "options keep the keyboard in the field")
    }

    func testEscapeClosesTheBarFromTheFieldAndFromTheEditor() throws {
        try open("one two")
        controller.findInFile(nil)
        host.type("two")
        host.press("escape")
        XCTAssertNil(bar)
        XCTAssertTrue(host.firstResponder === editor, "back to typing, with the match selected")
        XCTAssertEqual(selected, NSRange(location: 4, length: 3))

        controller.findInFile(nil)
        controller.focusEditor(nil)
        host.press("escape")
        XCTAssertNil(bar)
    }

    func testItOpensWithTheSelectedTextAndKeepsTheLastSearchOtherwise() throws {
        try open("a.b a.b")
        editor.setSelectedRange(NSRange(location: 4, length: 3))
        controller.findInFile(nil)
        XCTAssertEqual(shown, "2 of 2")
        host.press("escape")
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        controller.findInFile(nil)
        XCTAssertEqual(shown, "2 results")
        click("Use Regular Expression")
        host.type("a.")
        XCTAssertEqual(shown, "1 of 2", "typing replaces the last search")
        controller.focusEditor(nil)
        editor.setSelectedRange(NSRange(location: 0, length: 3))
        controller.findInFile(nil)
        XCTAssertEqual(shown, "1 of 2")
        host.press("right")
        host.press("backspace")
        host.type("x")
        XCTAssertEqual(shown, "No results", "the selection was escaped: its dot isn't any character")
    }

    func testReplacing() throws {
        try open("cat cat cat")
        controller.replaceInFile(nil)
        host.type("cat")
        host.press("tab")
        host.type("cow")
        host.press("enter")
        XCTAssertEqual(editor.string, "cow cat cat")
        click("Replace All")
        XCTAssertEqual(editor.string, "cow cow cow")
        XCTAssertEqual(shown, "2 replaced")
        XCTAssertEqual(controller.window?.isDocumentEdited, true)
    }

    func testEveryControlFitsInANarrowEditor() throws {
        try open("cat")
        controller.window!.setContentSize(NSSize(width: 640, height: 400))
        controller.replaceInFile(nil)
        content.layoutSubtreeIfNeeded()
        for button in bar!.allDescendants(of: FlatButton.self) {
            XCTAssertTrue(bar!.bounds.contains(button.convert(button.bounds, to: bar)), "\(button.accessibilityLabel()!) is cut off")
        }
    }

    func testOnlyOptionsStayLitAfterAPress() throws {
        try open("milk milk milk")
        controller.replaceInFile(nil)
        host.type("milk")
        for label in ["Next Match", "Previous Match", "Replace", "Toggle Replace"] {
            let before = background(label)
            host.hover(button(label))
            XCTAssertNotEqual(background(label), before, "\(label) lights up under the mouse")
            click(label)
            host.hover(button(label), false)
            XCTAssertEqual(background(label), before, "\(label) goes back to normal")
        }
        let off = background("Match Case")
        click("Match Case")
        XCTAssertNotEqual(background("Match Case"), off)
        click("Match Case")
        XCTAssertEqual(background("Match Case"), off)
    }

    func testVoiceOverHearsWhetherAnOptionIsOn() throws {
        try open("milk")
        controller.findInFile(nil)
        // What VoiceOver reads is the button's cell.
        func role(_ label: String) -> NSAccessibility.Role? { button(label).cell?.accessibilityRole() }
        func isOn(_ label: String) -> Bool? { (button(label).cell?.accessibilityValue() as? NSNumber)?.boolValue }
        XCTAssertEqual(role("Match Case"), .checkBox)
        XCTAssertEqual(isOn("Match Case"), false)
        click("Match Case")
        XCTAssertEqual(isOn("Match Case"), true)
        click("Next Match")
        XCTAssertEqual(role("Next Match"), .button)
        XCTAssertNotEqual(isOn("Next Match"), true, "only options are on or off")
    }

    func testTheCloseButtonIsntLitWhenTheBarOpensAgain() throws {
        try open("milk")
        controller.findInFile(nil)
        let before = background("Close Find")
        host.hover(button("Close Find"))
        click("Close Find")
        controller.findInFile(nil)
        XCTAssertEqual(background("Close Find"), before)
    }

    func testFindNextWorksWithTheBarClosed() throws {
        try open("a b a")
        controller.findNext(nil)
        XCTAssertNotNil(bar, "nothing to look for yet: it asks")
        host.type("a")
        host.press("escape")
        controller.findNext(nil)
        XCTAssertEqual(selected, NSRange(location: 4, length: 1))
        XCTAssertNil(bar)
    }

    func testTheBarStaysOpenAcrossTabsAndSearchesTheActiveOne() throws {
        try open("milk")
        controller.findInFile(nil)
        host.type("milk")
        try controller.open(path: fixture.write("milk milk", to: "b.txt"))
        XCTAssertEqual(shown, "2 results", "without moving the cursor")
        XCTAssertEqual(selected.length, 0)
    }

    func testOpeningTheBarPushesTheTextDownOnlyAtTheTop() throws {
        try open((1...400).map { "line \($0)" }.joined(separator: "\n"))
        func textTop() -> CGFloat { editor.convert(NSPoint.zero, to: nil).y }
        let top = textTop()
        controller.findInFile(nil)
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(top - textTop(), bar!.frame.height, accuracy: 0.5, "the first line stays in view, below the bar")
        host.press("escape")
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(textTop(), top, accuracy: 0.5)

        editor.enclosingScrollView!.contentView.scroll(to: NSPoint(x: 0, y: 600))
        let scrolled = textTop()
        controller.replaceInFile(nil)
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(textTop(), scrolled, accuracy: 0.5, "the text doesn't move")
        host.press("escape")
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(textTop(), scrolled, accuracy: 0.5)
    }
}
