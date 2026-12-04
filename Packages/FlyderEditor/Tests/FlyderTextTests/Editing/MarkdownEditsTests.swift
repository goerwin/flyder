import XCTest
@testable import FlyderText

final class MarkdownEditsTests: XCTestCase {
    /// Applies `action` with the caret at the end of the text, as many times as asked.
    private func apply(_ action: (NSRange, String) -> TextEdit?, to text: String, times: Int = 1) -> String {
        var text = text
        for _ in 0..<times {
            guard let edit = action(NSRange(location: (text as NSString).length, length: 0), text) else { break }
            text = (text as NSString).replacingCharacters(in: edit.range, with: edit.text)
        }
        return text
    }

    func testHeadingCyclesThroughLevelsThenBackToText() {
        XCTAssertEqual(apply(MarkdownEdits.heading, to: "Plan"), "# Plan")
        XCTAssertEqual(apply(MarkdownEdits.heading, to: "# Plan"), "## Plan")
        XCTAssertEqual(apply(MarkdownEdits.heading, to: "###### Plan"), "Plan")
        XCTAssertEqual(apply(MarkdownEdits.heading, to: "#hashtag"), "# #hashtag")
    }

    func testListAndCheckboxKeepTheIndentation() {
        XCTAssertEqual(apply(MarkdownEdits.list, to: "  milk"), "  - milk")
        XCTAssertEqual(apply(MarkdownEdits.list, to: "  - milk"), "  milk")
        XCTAssertEqual(apply(MarkdownEdits.checkbox, to: "\tmilk"), "\t- [ ] milk")
        XCTAssertEqual(apply(MarkdownEdits.checkbox, to: "- milk"), "- [ ] milk")
        XCTAssertEqual(apply(MarkdownEdits.checkbox, to: "- [ ] milk"), "- [x] milk")
        XCTAssertEqual(apply(MarkdownEdits.checkbox, to: "- [X] milk"), "- milk")
    }

    func testEveryTouchedLineChangesButEmptyOnes() {
        let text = "a\n\nb\nc"
        let edit = MarkdownEdits.list(NSRange(location: 0, length: 4), in: text)!
        XCTAssertEqual((text as NSString).replacingCharacters(in: edit.range, with: edit.text), "- a\n\n- b\nc")
        XCTAssertEqual(edit.selection, NSRange(location: 0, length: 8), "the selection still covers the same lines")
    }

    func testTheCaretStaysOnTheSameText() {
        let edit = MarkdownEdits.heading(NSRange(location: 2, length: 0), in: "Plan")!
        XCTAssertEqual(edit.selection.location, 4, "after 'Pl' in '# Plan'")
    }

    func testCodeAndLinkWrapTheSelection() {
        func apply(_ edit: TextEdit, to text: String) -> (String, Int) {
            ((text as NSString).replacingCharacters(in: edit.range, with: edit.text), edit.selection.location)
        }
        let text = "see docs"
        XCTAssertTrue(apply(MarkdownEdits.code(NSRange(location: 4, length: 0), in: text), to: text) == ("see `docs", 5))
        XCTAssertTrue(apply(MarkdownEdits.code(NSRange(location: 4, length: 4), in: text), to: text) == ("see `docs`", 10))
        XCTAssertTrue(apply(MarkdownEdits.link(NSRange(location: 4, length: 0), in: text), to: text) == ("see []()docs", 5), "in the brackets")
        XCTAssertTrue(apply(MarkdownEdits.link(NSRange(location: 4, length: 4), in: text), to: text) == ("see [docs]()", 11), "in the parentheses")
    }
}
