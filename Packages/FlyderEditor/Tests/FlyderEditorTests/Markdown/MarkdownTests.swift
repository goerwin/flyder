import XCTest
@testable import FlyderEditor

final class MarkdownTests: XCTestCase {
    /// The styled pieces of a line, as (text, style), in order of position.
    private func styles(_ text: String, fence: Markdown.Fence? = nil) -> [String] {
        let line = Markdown.line(text, fence: fence)
        return line.spans
            .sorted { ($0.range.location, -$0.range.length) < ($1.range.location, -$1.range.length) }
            .map { "\((text as NSString).substring(with: $0.range)):\($0.style)" }
    }

    func testHeadings() {
        XCTAssertEqual(styles("## Title\n"), ["## Title:heading", "##:syntax"])
        XCTAssertEqual(styles("#hashtag\n"), [], "needs a space after #")
    }

    func testBoldItalicAndCode() {
        XCTAssertEqual(styles("a **b** c"), ["**b**:strong", "**:syntax", "**:syntax"])
        XCTAssertEqual(styles("a *b* _c_"), ["*b*:emphasis", "*:syntax", "*:syntax", "_c_:emphasis", "_:syntax", "_:syntax"])
        XCTAssertEqual(styles("run `ls *.md*` now"), ["`ls *.md*`:code", "`:syntax", "`:syntax"], "nothing inside code is styled")
        XCTAssertEqual(styles("`a` **b**"), ["`a`:code", "`:syntax", "`:syntax", "**b**:strong", "**:syntax", "**:syntax"], "styles next to code still apply")
    }

    func testUnderscoresInsideWordsAreNotItalic() {
        XCTAssertEqual(styles("snake_case_name"), [])
    }

    func testLinks() {
        XCTAssertEqual(styles("see [docs](https://x.io)"), ["[docs](https://x.io):syntax", "docs:link"])
        XCTAssertEqual(styles("<https://x.io>"), ["<https://x.io>:link"])
    }

    func testListsAndQuotes() {
        XCTAssertEqual(styles("  - item"), ["-:listMarker"])
        XCTAssertEqual(styles("12. item"), ["12.:listMarker"])
        XCTAssertEqual(styles("> said"), ["> said:quote", ">:syntax"])
        XCTAssertEqual(Markdown.line("> said", fence: nil).block, .quote)
        XCTAssertEqual(styles("---"), ["---:syntax"], "a rule, not a list")
    }

    func testCodeFencesCarryOverLines() {
        let open = Markdown.line("```swift\n", fence: nil)
        XCTAssertEqual(open.fence, Markdown.Fence("```", language: .generic))
        XCTAssertEqual(open.block, .codeStart)
        XCTAssertEqual(styles("# not a heading\n", fence: Markdown.Fence("```")), [], "code inside a block isn't styled")
        XCTAssertEqual(Markdown.line("# not a heading\n", fence: Markdown.Fence("```")).block, .code)
        XCTAssertEqual(Markdown.line("```\n", fence: Markdown.Fence("```")).block, .codeEnd)
        XCTAssertEqual(Markdown.line("~~~\n", fence: Markdown.Fence("```")).fence, Markdown.Fence("```"), "a different fence doesn't close it")
        XCTAssertEqual(Markdown.line("````\n", fence: Markdown.Fence("```")).fence, nil, "a longer one does")
        XCTAssertEqual(Markdown.line("``\n", fence: Markdown.Fence("```")).fence, Markdown.Fence("```"), "a shorter one doesn't")
    }

    func testDocumentStylesEveryLineWithTheFenceState() {
        let lines = Highlighting.markdown.document("# A\n```\n*x*\n```\n*y*")
        XCTAssertEqual(lines.map(\.range.location), [0, 4, 8, 12, 16])
        XCTAssertEqual(lines.map(\.line.block), [nil, .codeStart, .code, .codeEnd, nil])
        XCTAssertEqual(lines[2].line.spans, [], "*x* is code, not emphasis")
        XCTAssertEqual(lines[4].line.spans.first?.style, .emphasis)
    }

    func testDocumentCanStartMidwayInsideAFence() {
        let lines = Highlighting.markdown.document("# A\n*x*\n```\n*y*", from: 4, after: Markdown.Fence("```"))
        XCTAssertEqual(lines.map(\.range.location), [4, 8, 12])
        XCTAssertEqual(lines[0].line.block, .code)
        XCTAssertNil(lines[1].line.fence, "the fence closes")
        XCTAssertEqual(lines[2].line.spans.first?.style, .emphasis)
    }

    func testTaggedCodeBlocksAreColoredAndUntaggedOnesAreNot() {
        let lines = Highlighting.markdown.document("```ts\nconst a = 1 /* x\ny */ \"s\"\n```\n```\nconst b\n```\n")
        let text = "```ts\nconst a = 1 /* x\ny */ \"s\"\n```\n```\nconst b\n```\n" as NSString
        func styled(_ index: Int) -> [String] {
            lines[index].line.spans.map { "\(text.substring(with: NSRange(location: lines[index].range.location + $0.range.location, length: $0.range.length))):\($0.style)" }
        }
        XCTAssertEqual(lines[0].line.fence?.language, .javascript)
        XCTAssertEqual(styled(1), ["const:codeKeyword", "1:codeNumber", "/* x:codeComment"])
        XCTAssertEqual(styled(2), ["y */:codeComment", "\"s\":codeString"], "a block comment carries over lines")
        XCTAssertEqual(styled(5), [], "a fence without a language isn't colored")
    }

    func testRangesAreUTF16() {
        XCTAssertEqual(styles("😀 **b**"), ["**b**:strong", "**:syntax", "**:syntax"])
    }
}
