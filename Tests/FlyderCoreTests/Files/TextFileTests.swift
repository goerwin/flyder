import XCTest
@testable import FlyderCore

final class TextFileTests: XCTestCase {
    func testLFFileRoundTripsUnchanged() throws {
        let data = Data("# Title\nbody\n".utf8)
        let file = try TextFile(decoding: data)
        XCTAssertEqual(file.text, "# Title\nbody\n")
        XCTAssertEqual(file.lineEnding, .lf)
        XCTAssertEqual(file.encoded(), data)
    }

    func testCRLFFileIsEditedAsLFAndSavedAsCRLF() throws {
        var file = try TextFile(decoding: Data("a\r\nb\r\n".utf8))
        XCTAssertEqual(file.text, "a\nb\n")
        XCTAssertEqual(file.lineEnding, .crlf)

        file.text += "c\n"
        XCTAssertEqual(file.encoded(), Data("a\r\nb\r\nc\r\n".utf8))
    }

    func testBOMIsHiddenFromTextAndKeptOnSave() throws {
        let data = Data([0xEF, 0xBB, 0xBF] + Array("hola\n".utf8))
        let file = try TextFile(decoding: data)
        XCTAssertEqual(file.text, "hola\n")
        XCTAssertEqual(file.encoded(), data)
    }

    func testNonASCIITextSurvivesRoundTrip() throws {
        let data = Data("Año 🌎 ñandú\r\n".utf8)
        XCTAssertEqual(try TextFile(decoding: data).encoded(), data)
    }

    func testEmptyAndSingleLineFilesUseLF() throws {
        XCTAssertEqual(try TextFile(decoding: Data()).lineEnding, .lf)
        XCTAssertEqual(try TextFile(decoding: Data("no newline".utf8)).lineEnding, .lf)
        XCTAssertEqual(try TextFile(decoding: Data("\nstarts with newline".utf8)).lineEnding, .lf)
    }

    func testFileWithNULByteIsRefusedAsBinary() {
        XCTAssertThrowsError(try TextFile(decoding: Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x01]))) {
            XCTAssertEqual($0 as? TextFileError, .binary)
        }
    }

    func testInvalidUTF8IsRefused() {
        XCTAssertThrowsError(try TextFile(decoding: Data([0x61, 0xFF, 0x62]))) {
            XCTAssertEqual($0 as? TextFileError, .notUTF8)
        }
    }
}
