import XCTest
import FlyderText

final class TextFinderTests: XCTestCase {
    /// The matched texts.
    private func found(_ query: FindQuery, in text: String) -> [String]? {
        TextFinder(query)?.matches(in: text, timeout: 5).ranges.map { (text as NSString).substring(with: $0) }
    }

    private func replacingAll(_ query: FindQuery, in text: String, with replacement: String) -> String? {
        guard let edit = TextFinder(query)?.replaceAll(in: text, with: replacement, caret: 0, timeout: 5)?.edit else { return nil }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.text)
    }

    func testPlainTextIgnoresCaseUnlessAsked() {
        XCTAssertEqual(found(FindQuery(text: "milk"), in: "Milk milk ñ😀MILK"), ["Milk", "milk", "MILK"])
        XCTAssertEqual(found(FindQuery(text: "milk", caseSensitive: true), in: "Milk milk MILK"), ["milk"])
        XCTAssertEqual(found(FindQuery(text: "a.b*"), in: "axb a.b*"), ["a.b*"], "not a regular expression")
    }

    func testWholeWord() {
        XCTAssertEqual(found(FindQuery(text: "milk", wholeWord: true), in: "milkman milk, soymilk"), ["milk"])
        XCTAssertEqual(found(FindQuery(text: "-x", wholeWord: true), in: "ls -x -xy"), ["-x"], "words that start with punctuation too")
        XCTAssertEqual(found(FindQuery(text: "a|b", wholeWord: true, regex: true), in: "ab a b"), ["a", "b"])
    }

    func testRegularExpressions() {
        XCTAssertEqual(found(FindQuery(text: "^- \\w+$", regex: true), in: "- one\n- two three\n- four"), ["- one", "- four"], "^ and $ are each line's")
        XCTAssertNil(found(FindQuery(text: "(", regex: true), in: "("), "invalid")
    }

    func testTheLimitSaysThereIsMore() {
        let finder = TextFinder(FindQuery(text: "a"))!
        XCTAssertEqual(finder.matches(in: "aaa", limit: 2, timeout: 5).ranges.count, 2)
        XCTAssertTrue(finder.matches(in: "aaa", limit: 2, timeout: 5).isLimited)
        XCTAssertFalse(finder.matches(in: "aa", limit: 2, timeout: 5).isLimited, "exactly as many as the limit")
    }

    func testAnEndlessRegularExpressionStops() {
        let finder = TextFinder(FindQuery(text: "(a|aa)+$", regex: true))!
        let text = String(repeating: "a", count: 200) + "b"
        XCTAssertTrue(finder.matches(in: text, timeout: 0.1).isLimited)
        XCTAssertNil(finder.replaceAll(in: text + "\na", with: "x", caret: 0, timeout: 0.1), "a part isn't replaced")
    }

    func testReplacingAll() {
        XCTAssertEqual(replacingAll(FindQuery(text: "cat"), in: "a cat, a Cat.", with: "$1 \\n"), "a $1 \\n, a $1 \\n.", "used as it is")
        XCTAssertNil(replacingAll(FindQuery(text: "cat"), in: "dog", with: "cow"))
        XCTAssertEqual(replacingAll(FindQuery(text: "^", regex: true), in: "a\nb", with: "- "), "- a\n- b")
    }

    func testReplacingWithGroupsAndEscapes() {
        let query = FindQuery(text: "(\\w+)=(\\w+)", regex: true)
        XCTAssertEqual(replacingAll(query, in: "a=b c=d", with: "$2=$1"), "b=a d=c")
        XCTAssertEqual(replacingAll(query, in: "a=b", with: "$1\\n\\t$2"), "a\n\tb")
        XCTAssertEqual(replacingAll(query, in: "a=b", with: "\\$1 \\\\ \\d \\"), "$1 \\ \\d \\")
    }

    func testReplacingAllKeepsTheCaretAtItsPlaceInTheText() {
        func caret(from caret: Int) -> Int? {
            TextFinder(FindQuery(text: "cat"))!.replaceAll(in: "cat cat dog", with: "horse", caret: caret, timeout: 5)?.edit.selection.location
        }
        XCTAssertEqual(caret(from: 8), 12, "before dog")
        XCTAssertEqual(caret(from: 5), 6, "inside a match: at its start")
        XCTAssertEqual(caret(from: 0), 0)
    }

    func testReplacingOneMatchSeesTheTextAroundIt() {
        let text = "xcat cat"
        let finder = TextFinder(FindQuery(text: "(c)at", wholeWord: true, regex: true))!
        XCTAssertEqual(finder.replacement(at: NSRange(location: 5, length: 3), in: text, with: "$1ow"), "cow")
        XCTAssertNil(finder.replacement(at: NSRange(location: 1, length: 3), in: text, with: "$1ow"), "not a whole word")
        XCTAssertNil(finder.replacement(at: NSRange(location: 5, length: 2), in: text, with: "$1ow"), "not the whole match")
    }
}
