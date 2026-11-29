import XCTest
@testable import FlyderCore

final class PaletteQueryTests: XCTestCase {
    func testPlainTextSearchesFiles() {
        XCTAssertEqual(PaletteQuery("notes"), .files("notes", line: nil))
        XCTAssertEqual(PaletteQuery(""), .files("", line: nil))
    }

    func testAColonAndNumberAfterAFileQueryOpensAtThatLine() {
        XCTAssertEqual(PaletteQuery("notes:12"), .files("notes", line: 12))
        XCTAssertEqual(PaletteQuery("notes:"), .files("notes:", line: nil))
        XCTAssertEqual(PaletteQuery("a:b"), .files("a:b", line: nil))
    }

    func testGreaterThanSearchesCommands() {
        XCTAssertEqual(PaletteQuery(">save"), .commands("save"))
        XCTAssertEqual(PaletteQuery(">"), .commands(""))
    }

    func testLeadingColonGoesToALine() {
        XCTAssertEqual(PaletteQuery(":42"), .line(42))
        XCTAssertEqual(PaletteQuery(": 7 "), .line(7))
        XCTAssertEqual(PaletteQuery(":"), .line(nil))
        XCTAssertEqual(PaletteQuery(":1"), .line(1))
        XCTAssertEqual(PaletteQuery(":0"), .line(nil))
        XCTAssertEqual(PaletteQuery(":0"), .line(nil))
        XCTAssertEqual(PaletteQuery(":abc"), .line(nil))
    }

    func testLineCount() {
        XCTAssertEqual(TextPosition.lineCount(in: ""), 1)
        XCTAssertEqual(TextPosition.lineCount(in: "a\nb\n"), 3)
    }
}
