import XCTest
@testable import FlyderEditor

/// Markdown highlighting as it's drawn while typing (F19). What each piece of syntax gets is in
/// Markdown/ (MarkdownTests, CodeSyntaxTests); these check the editor applies it live.
@MainActor
final class MarkdownStylingTests: XCTestCase {
    private let notes = "# Title\nplain\n*slanted* and `code`\n```ts\nconst zz = 'str' // remark\n```\n"

    private func isBold(_ font: NSFont) -> Bool { font.fontDescriptor.symbolicTraits.contains(.bold) }
    private func isItalic(_ font: NSFont) -> Bool { font.fontDescriptor.symbolicTraits.contains(.italic) }

    func testHeadingsEmphasisAndCodeAreHighlighted() {
        let editor = EditorDriver(text: notes, head: 0, highlighting: .markdown)
        XCTAssertTrue(editor.wait { self.isBold(editor.style(of: "Title").font) })
        XCTAssertTrue(isItalic(editor.style(of: "slanted").font))
        XCTAssertNotEqual(editor.style(of: "code").color, editor.style(of: "plain").color)
        XCTAssertFalse(isBold(editor.style(of: "plain").font) || isItalic(editor.style(of: "plain").font))
    }

    func testTaggedCodeBlocksColorKeywordsStringsAndComments() {
        let editor = EditorDriver(text: notes, head: 0, highlighting: .markdown)
        editor.wait { self.isBold(editor.style(of: "Title").font) }
        let colors = ["const", "'str'", "// remark", "zz"].map { editor.style(of: $0).color }
        XCTAssertEqual(Set(colors).count, 4)
        XCTAssertEqual(colors[3], editor.style(of: "plain").color, "names stay plain")
    }

    func testTypingACodeFenceTurnsTheLinesBelowIntoCodeAndUndoRestoresThem() {
        let editor = EditorDriver(text: notes, head: 0, highlighting: .markdown)
        editor.wait { self.isBold(editor.style(of: "Title").font) }
        let plain = editor.style(of: "plain")
        editor.type("```")
        editor.press("enter")
        XCTAssertTrue(editor.wait { editor.style(of: "Title") == plain && editor.style(of: "slanted") == plain }, "code is plain text on a band")
        editor.undo()
        editor.undo()
        XCTAssertTrue(editor.text.hasPrefix("# Title"))
        XCTAssertTrue(editor.wait { self.isBold(editor.style(of: "Title").font) && self.isItalic(editor.style(of: "slanted").font) })
    }

    func testTypingAHashMakesTheLineAHeadingWithoutChangingTheTextSize() {
        let editor = EditorDriver(text: notes, head: 8, highlighting: .markdown)
        editor.type("## ")
        XCTAssertTrue(editor.wait { self.isBold(editor.style(of: "plain").font) })
        XCTAssertEqual(editor.fontSizes.count, 1, "styling never shifts the layout")
    }

    func testJSONColorsKeysValuesAndCommentsAsYouType() {
        let json = "{\n  \"title\": \"Notes\",\n  \"pinned\": true,\n  \"count\": 42\n}\n"
        let editor = EditorDriver(text: json, head: 2, highlighting: .code(.json))
        let brace = editor.style(of: "{").color
        XCTAssertTrue(editor.wait { editor.style(of: "\"title\"").color != brace })
        let colors = ["\"title\"", "\"Notes\"", "true", "42"].map { editor.style(of: $0).color }
        XCTAssertEqual(Set(colors + [brace]).count, 5, "keys, strings, keywords and numbers each have a color")
        XCTAssertEqual(editor.style(of: "\"pinned\"").color, colors[0], "every key looks the same")

        editor.type("/* ")
        XCTAssertTrue(editor.wait { editor.style(of: "42").color == editor.style(of: "\"title\"").color }, "an open comment covers the lines below")
        XCTAssertEqual(editor.fontSizes.count, 1, "styling never shifts the layout")
    }

    func testOtherFilesArePlainText() {
        let editor = EditorDriver(text: notes, head: 0)
        XCTAssertTrue(editor.style(of: "Title") == editor.style(of: "plain"))
        XCTAssertFalse(isBold(editor.style(of: "Title").font))
    }
}
