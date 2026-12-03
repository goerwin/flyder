import XCTest
@testable import FlyderEditor

final class CodeSyntaxTests: XCTestCase {
    /// The colored pieces of a line, as "text:token".
    private func tokens(_ text: String, _ language: CodeSyntax.Language, inComment: Bool = false) -> [String] {
        var inComment = inComment
        return CodeSyntax.line(text, language: language, inComment: &inComment)
            .map { "\((text as NSString).substring(with: $0.range)):\($0.token)" }
    }

    func testTypeScript() {
        XCTAssertEqual(tokens("export const n: number = 0x1F // done", .javascript),
                       ["export:keyword", "const:keyword", "number:keyword", "0x1F:number", "// done:comment"])
        XCTAssertEqual(tokens(#"let s = `a ${b}` + 'it\'s' + "q""#, .javascript),
                       ["let:keyword", "`a ${b}`:string", #"'it\'s':string"#, #""q":string"#])
        XCTAssertEqual(tokens("x2 = a1 + 2.5", .javascript), ["2.5:number"], "digits inside names aren't numbers")
        XCTAssertEqual(tokens("$if = constant", .javascript), [], "keywords only as whole words")
    }

    func testJSON() {
        XCTAssertEqual(tokens(#"  "name" : "Flyder", "size": -1.5e3, "on": true, "x": null // note"#, .json),
                       [#""name":key"#, #""Flyder":string"#, #""size":key"#, "1.5e3:number", #""on":key"#, "true:keyword", #""x":key"#, "null:keyword", "// note:comment"])
        XCTAssertEqual(tokens(#"["a:b", "c\":d", 1]"#, .json), [#""a:b":string"#, #""c\":d":string"#, "1:number"], "a \":\" inside a value isn't a key")
        XCTAssertEqual(tokens("const if", .json), [], "only true, false and null are keywords")
    }

    func testShell() {
        XCTAssertEqual(tokens(#"if [ "$#" -gt 0 ]; then echo 'a\' # note"#, .shell),
                       ["if:keyword", #""$#":string"#, "0:number", "then:keyword", "echo:keyword", #"'a\':string"#, "# note:comment"])
        XCTAssertEqual(tokens("ls -done a#b", .shell), [], "flags and # inside a word aren't colored")
    }

    func testPythonAndOtherLanguages() {
        XCTAssertEqual(tokens("def f(): return None  # x", .python), ["def:keyword", "return:keyword", "None:keyword", "# x:comment"])
        XCTAssertEqual(tokens("func f() -> Int { nil } // x", .generic), ["func:keyword", "nil:keyword", "// x:comment"])
        XCTAssertEqual(tokens("key: true # x", .hashComments), ["true:keyword", "# x:comment"])
    }

    func testBlockCommentsCarryOverLines() {
        var inComment = false
        _ = CodeSyntax.line("a /* open", language: .generic, inComment: &inComment)
        XCTAssertTrue(inComment)
        XCTAssertEqual(tokens("still", .generic, inComment: true), ["still:comment"])
        _ = CodeSyntax.line("end */ if", language: .generic, inComment: &inComment)
        XCTAssertFalse(inComment)
        XCTAssertEqual(tokens("end */ if", .generic, inComment: true), ["end */:comment", "if:keyword"])
    }

    func testLanguageTags() {
        XCTAssertEqual(CodeSyntax.Language(tag: "TSX"), .javascript)
        XCTAssertEqual(CodeSyntax.Language(tag: "jsonc"), .json)
        XCTAssertEqual(CodeSyntax.Language(tag: "zsh"), .shell)
        XCTAssertEqual(CodeSyntax.Language(tag: "yaml"), .hashComments)
        XCTAssertEqual(CodeSyntax.Language(tag: "kotlin"), .generic)
        XCTAssertNil(CodeSyntax.Language(tag: ""))
    }
}
