import XCTest
@testable import FlyderCore

/// The README's settings table matches `Config.settings`, so a forgotten `make docs` fails the tests.
final class SettingsDocTests: XCTestCase {
    func testTheReadmeListsEverySettingAsTheCodeDescribesIt() throws {
        let readme = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../README.md")
        let text = try String(contentsOf: readme, encoding: .utf8)
        let start = try XCTUnwrap(text.range(of: "<!-- settings:start"), "the README has the settings markers")
        let end = try XCTUnwrap(text.range(of: "<!-- settings:end -->"))
        let afterStart = try XCTUnwrap(text[start.upperBound...].firstIndex(of: "\n"))
        let table = String(text[text.index(after: afterStart)..<end.lowerBound])
        XCTAssertEqual(table, Config.settingsMarkdown, "README.md's settings are out of date: run make docs")
    }
}
